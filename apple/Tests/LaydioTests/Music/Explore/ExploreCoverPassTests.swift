import Testing
import Foundation
@testable import Laydio

@Suite("Explore: cover pass") struct ExploreCoverPassTests {
    private final class Gauge: @unchecked Sendable {
        private let lock = NSLock(); private var now = 0, peak = 0
        func enter() { lock.lock(); now += 1; peak = max(peak, now); lock.unlock() }
        func leave() { lock.lock(); now -= 1; lock.unlock() }
        var highest: Int { lock.lock(); defer { lock.unlock() }; return peak }
    }

    @Test func aHundredCoverReadsRunAFewAtATime() async {
        let gauge = Gauge()
        let entries = Array(0..<100)
        let out: [Int: String] = await ExploreLiveCollectionLoader.boundedResults(entries, limit: 6) { i in
            gauge.enter(); defer { gauge.leave() }
            try? await Task.sleep(for: .milliseconds(5))
            return i % 10 == 0 ? nil : (i, "art\(i)")
        }
        #expect(out.count == 90 && out[1] == "art1" && out[10] == nil)
        #expect(gauge.highest <= 6, "at most 6 at once, saw \(gauge.highest)")
        #expect(gauge.highest > 1)
    }

    @Test func whenTheCoverPassRunsOutOfTimeOnlyDrawableCollectionsRemain() {
        func col(_ id: String, art: String?) -> ExploreCollection {
            ExploreCollection(id: ExploreCollectionID(raw: id), title: id, summary: nil, category: .editorial, providerID: "p", providerName: "p", artworkURL: art, contentTypes: [.playlists], itemCount: nil,
                              updatedAt: nil, retrievedAt: Date(), languageRaw: nil, externalURL: nil)
        }
        let kept = ExploreLiveCollectionLoader.drawable([col("a", art: "https://x/a.jpg"), col("b", art: nil)])
        #expect(kept.map(\.title) == ["a"])
    }

    @Test func genresAndMoodsComeFromOneTrendingAnswer() {
        let obj: [String: Any] = ["data": [["genre": "Electronic", "mood": "Energizing"], ["genre": "Electronic", "mood": "Peaceful"], ["genre": "Hip-Hop/Rap", "mood": "Energizing"]]]
        #expect(ExploreLiveCollectionLoader.audiusGenres(in: obj) == ["Electronic", "Hip-Hop/Rap"])
        #expect(ExploreLiveCollectionLoader.audiusMoods(in: obj) == ["Energizing", "Peaceful"])
        #expect(ExploreLiveCollectionLoader.audiusGenres(in: nil).isEmpty && ExploreLiveCollectionLoader.audiusMoods(in: nil).isEmpty)
    }

    @Test func coversFoundBeforeTheTimeLimitSurviveIt() {
        func col(_ id: String, art: String?) -> ExploreCollection {
            ExploreCollection(id: ExploreCollectionID(raw: id), title: id, summary: nil, category: .editorial, providerID: "p", providerName: "p", artworkURL: art, contentTypes: [.playlists], itemCount: nil,
                              updatedAt: nil, retrievedAt: Date(), languageRaw: nil, externalURL: nil)
        }
        let list = [col("own", art: "https://x/own.jpg"), col("found", art: nil), col("slow", art: nil)]
        let box = ExploreLiveCollectionLoader.CoverBox()
        box.set(1, col("found", art: "https://x/found.jpg"))
        let kept = ExploreLiveCollectionLoader.drawable(box.applied(to: list))
        #expect(kept.map(\.title) == ["own", "found"], "the cover found in time stays; only the one still without a picture is left out")
    }
}
