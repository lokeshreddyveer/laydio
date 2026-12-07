import Testing
import Foundation
@testable import Laydio

// Listen Now follows the person's languages like autoplay: their languages first (most played first), unknown next, other languages last; nothing removed.
@Suite("Listen Now: language order") struct HomeLanguageOrderTests {
    private func item(_ id: String, _ bucket: String, artist: String) -> HomeItem {
        var i = HomeItem.make(HomePersona.track(id, "Song \(id)", artist: artist)); i.bucket = bucket; return i
    }

    @Test func ranksTheMainLanguageThenOthersPlayedThenUnknownThenTheRest() {
        let ranking = ["telugu", "tamil"]
        #expect(HomeLanguageOrder.rank("telugu", in: ranking) == 0)
        #expect(HomeLanguageOrder.rank("tamil", in: ranking) == 1)
        #expect(HomeLanguageOrder.rank("", in: ranking) == 2 && HomeLanguageOrder.rank("latin", in: ranking) == 2)
        #expect(HomeLanguageOrder.rank("hindi", in: ranking) == 3)
    }

    @Test func orderKeepsEverySongAndPutsTheMainLanguageFirst() {
        let items = [item("h", "hindi", artist: "A"), item("u", "", artist: "B"), item("t1", "telugu", artist: "C"), item("ta", "tamil", artist: "D"), item("t2", "telugu", artist: "E")]
        let out = HomeLanguageOrder.order(items, ranking: ["telugu", "tamil"]) { $0.bucket }
        #expect(Set(out.map(\.id)) == Set(items.map(\.id)) && out.count == items.count)
        #expect(out.prefix(2).allSatisfy { $0.bucket == "telugu" })
        #expect(out.map(\.bucket).suffix(3) == ["tamil", "", "hindi"])
    }

    @Test func noKnownLanguageLeavesTheOrderAlone() {
        let items = [item("a", "", artist: "A"), item("b", "hindi", artist: "B")]
        #expect(HomeLanguageOrder.order(items, ranking: []) { $0.bucket }.map(\.id) == items.map(\.id))
    }

    @Test func theMainLanguageShelfFollowsQuickPicks() {
        var feed = HomeFeed(seed: 1, composedAt: Date(), mode: .full)
        let mk = { (id: String, kind: HomeSectionKind) in HomeSection(id: id, kind: kind, title: id, reason: nil, items: []) }
        feed.sections = [mk("quickPicks", .quickPicks), mk("recentlyPlayed", .recentlyPlayed), mk("madeForYou", .madeForYou), mk("languageMix-telugu", .languageMix)]
        var taste = HomeTaste()
        taste.bucketShare = ["telugu": 0.7, "latin": 0.3]
        HomeLanguageOrder.apply(&feed, taste: taste)
        #expect(feed.sections.map(\.id) == ["quickPicks", "languageMix-telugu", "recentlyPlayed", "madeForYou"])
    }
}
