import Foundation
import Testing
@testable import Laydio

private typealias T = GraphTestSupport

/// The same rules must hold in the SQLite store and in the in-memory one the other tests lean on.
@Suite("Both graph stores follow one contract") struct StoreContractTests {
    private func eachStore(_ body: (any MusicGraphStoring) async throws -> Void) async throws {
        try await body(MusicInMemoryGraph())
        let (s, dir) = T.makeStore(); defer { T.cleanup(dir) }
        try await body(s)
    }

    @Test func aBetterPictureReplacesAThumbnailButNotTheOtherWayAround() async throws {
        try await eachStore { s in
            func film(_ image: String) -> MusicEntityDraft {
                var d = MusicEntityDraft(kind: .film, name: "Some Film", year: 2010, externalIDs: [ExternalID(.tmdbMovie, "55")])
                d.imageRef = image
                return d
            }
            let id = try await s.upsert(film("https://example.com/small.jpg")).id
            _ = try await s.upsert(film("https://image.tmdb.org/t/p/w500/poster.jpg"))
            #expect(try await s.entity(id)?.imageRef == "https://image.tmdb.org/t/p/w500/poster.jpg")
            _ = try await s.upsert(film("https://example.com/other.jpg"))
            #expect(try await s.entity(id)?.imageRef == "https://image.tmdb.org/t/p/w500/poster.jpg")
        }
    }

    @Test func aPersonRowNamedAfterWikiMarkupIsNotReturned() async throws {
        try await eachStore { s in
            let id = try await s.upsert(T.person("Infobox", ids: [ExternalID(.wikidata, "Q999")])).id
            #expect(try await s.entity(id) == nil)
        }
    }

    @Test func onlyAFilmBelongsToAFranchise() {
        #expect(MusicPredicate.inFranchise.accepts(subject: .film, object: .series))
        #expect(!MusicPredicate.inFranchise.accepts(subject: .series, object: .series))
        #expect(!MusicPredicate.inFranchise.accepts(subject: .film, object: .film))
    }
}
