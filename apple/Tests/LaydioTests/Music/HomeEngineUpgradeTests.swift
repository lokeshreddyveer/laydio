import Foundation
import Testing
@testable import Laydio

@Suite("Listen Now: skips, completion, learned shelf order, page rhythm")
struct HomeEngineUpgradeTests {
    private func track(_ n: Int, artist: String = "A") -> MusicTrack {
        MusicTrack(id: "t\(n)", providerID: "p", title: "Song \(n)", durationMs: 200_000, artists: [MusicArtistRef(id: "a-\(artist)", name: artist)])
    }
    private func play(_ t: MusicTrack, daysAgo: Double, ms: Int64) -> PlayRecord { PlayRecord(track: t, at: Date().addingTimeInterval(-daysAgo * 86_400), playedMs: ms) }

    @Test func aSongThatIsSkippedSinksBelowOneThatIsFinished() {
        let kept = track(1), skipped = track(2, artist: "B")
        var h: [PlayRecord] = []
        for d in 1...4 { h.append(play(kept, daysAgo: Double(d), ms: 200_000)); h.append(play(skipped, daysAgo: Double(d), ms: 200_000)) }
        for d in 1...6 { h.append(play(skipped, daysAgo: Double(d) / 2, ms: 20_000)) }   // six skips
        let taste = HomeTaste.build(history: h, liked: [], followed: [], now: Date())
        #expect(taste.tracks.first?.track.id == "t1")
        #expect(taste.tracks.first { $0.track.id == "t2" }!.skips > 1)
    }

    @Test func aSongOnlyEverSkippedIsNotInTheTaste() {
        let t = track(3)
        let taste = HomeTaste.build(history: [play(t, daysAgo: 1, ms: 20_000)], liked: [], followed: [], now: Date())
        #expect(taste.tracks.isEmpty && taste.countedPlays == 0)
    }

    @Test func aFinishedPlayWeighsMoreThanAHalfHeardOne() {
        let a = track(4), b = track(5, artist: "B")
        let taste = HomeTaste.build(history: [play(a, daysAgo: 1, ms: 200_000), play(b, daysAgo: 1, ms: 100_000)], liked: [], followed: [], now: Date())
        #expect(taste.tracks[0].track.id == "t4")
    }

    private func section(_ id: String, _ kind: HomeSectionKind, _ item: HomeItem.Kind = .track) -> HomeSection {
        var i = HomeItem.make(track(id.hashValue & 0xffff)); i.kind = item
        return HomeSection(id: id, kind: kind, title: id, reason: nil, items: [i])
    }

    @Test func aNewListenerKeepsTheDesignedOrder() {
        var s = [section("quickPicks", .quickPicks), section("rediscover", .rediscover), section("newForYou", .newForYou, .album), section("madeForYou", .madeForYou)]
        let before = s.map(\.id)
        HomeShelfAffinity().reorder(&s, seed: 7, mainLanguage: nil)
        #expect(s.map(\.id) == before)
    }

    @Test func aShelfThatIsPlayedFromRisesAndAnchorsStay() {
        var aff = HomeShelfAffinity()
        for _ in 0..<12 { aff.stats["madeForYou", default: .init()].shown += 1; aff.stats["madeForYou"]!.engaged += 1 }
        for k in ["rediscover", "newForYou", "yourDecade"] { aff.stats[k] = .init(shown: 12, engaged: 0) }
        var s = [section("quickPicks", .quickPicks), section("rediscover", .rediscover), section("newForYou", .newForYou, .album), section("yourDecade", .yourDecade), section("madeForYou", .madeForYou, .mix)]
        aff.reorder(&s, seed: 3, mainLanguage: nil)
        #expect(s.first?.id == "quickPicks")
        #expect(s.firstIndex { $0.id == "madeForYou" }! < 4)
        #expect(Set(s.map(\.id)).count == 5)
    }

    @Test func theSameSeedGivesTheSameOrder() {
        var aff = HomeShelfAffinity()
        for k in ["a", "b", "c", "d"] { aff.stats[k] = .init(shown: 10, engaged: 2) }
        let base = ["a", "b", "c", "d"].map { section($0, .because) }
        var x = base, y = base
        aff.reorder(&x, seed: 99, mainLanguage: nil); aff.reorder(&y, seed: 99, mainLanguage: nil)
        #expect(x.map(\.id) == y.map(\.id))
    }

    @Test func lookAlikeShelvesAreNotShownBackToBack() {
        var s = [section("quickPicks", .quickPicks), section("a1", .because, .artist), section("a2", .because, .artist), section("alb", .newForYou, .album)]
        HomePageRhythm.separate(&s, mainLanguage: nil)
        #expect(s.map(\.id) == ["quickPicks", "a1", "alb", "a2"])
    }

    @Test func engagementFadesAndIsCountedPerFamily() {
        var aff = HomeShelfAffinity()
        aff.noteShown([section("similarArtists-adele", .because, .artist), section("similarArtists-queen", .because, .artist)])
        #expect(aff.stats["similarArtists"]?.shown == 2)
        aff.noteShown([])
        #expect(aff.stats["similarArtists"]!.shown < 2)
    }
}
