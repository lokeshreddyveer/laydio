import Testing
@testable import Laydio

@Suite("Artist catalog cache")
struct ArtistCatalogCacheTests {
    private func data(truncated: Bool = false) -> MusicPersonViewData {
        MusicPersonViewData(person: MusicEntityID(kind: .person, token: "p"), view: .singer, sections: [], complete: true, truncated: truncated)
    }

    @Test func theSameViewDataIsBuiltOnceHoweverOftenItIsAsked() {
        let cache = MusicArtistCatalogCache()
        for _ in 0..<5 { _ = cache.catalog(for: data()) }
        #expect(cache.builds == 1)
    }

    @Test func newViewDataIsBuiltAgainAndNoDataGivesNoCatalog() {
        let cache = MusicArtistCatalogCache()
        _ = cache.catalog(for: data())
        _ = cache.catalog(for: data(truncated: true))
        #expect(cache.builds == 2)
        #expect(cache.catalog(for: nil) == nil)
        #expect(cache.builds == 2)
    }
}
