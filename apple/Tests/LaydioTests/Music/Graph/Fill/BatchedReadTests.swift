import Foundation
import Testing
@testable import Laydio

private typealias T = GraphTestSupport

@Suite("Batched graph reads") struct BatchedReadTests {
    private func eachStore(_ body: (any MusicGraphStoring) async throws -> Void) async throws {
        try await body(MusicInMemoryGraph())
        let (s, dir) = T.makeStore(); defer { T.cleanup(dir) }
        try await body(s)
    }

    @Test func manyEntitiesAnswerLikeOneByOne() async throws {
        try await eachStore { s in
            let a = try await s.upsert(T.person("Alka Yagnik", ids: [ExternalID(.wikidata, "Q1")])).id
            let b = try await s.upsert(T.person("Udit Narayan", ids: [ExternalID(.wikidata, "Q2")])).id
            let junk = try await s.upsert(T.person("Infobox", ids: [ExternalID(.wikidata, "Q3")])).id
            let loser = try await s.upsert(T.person("Udit N", ids: [ExternalID(.wikidata, "Q4")])).id
            let kept = try await s.mergeEntities(winner: b, loser: loser, byUser: true)
            let unknown = MusicEntityID(kind: .person, token: "nobody")
            let ids = [a, b, junk, loser, unknown]
            let batch = try await s.liveEntities(ids)
            for id in ids {
                let live = try await s.resolve(id) ?? id
                let one = try await s.entity(live)
                #expect(batch[id]?.id == (one?.state == .live ? one?.id : nil), "\(id)")
            }
            #expect(batch[loser]?.id == kept)      // a redirect is followed
            #expect(batch[junk] == nil && batch[unknown] == nil)
        }
    }

    @Test func edgesOfManyAnswerLikeOneByOne() async throws {
        try await eachStore { s in
            let p = try await s.upsert(T.person("Lata", ids: [ExternalID(.wikidata, "Q10")])).id
            let q = try await s.upsert(T.person("Asha", ids: [ExternalID(.wikidata, "Q11")])).id
            let r = try await s.upsert(MusicEntityDraft(kind: .recording, name: "Song", externalIDs: [ExternalID(.provider, "t:s1")])).id
            _ = try await s.addEdge(MusicEdge(subject: r, predicate: .performedBy, object: p), provenance: T.mb)
            let each = try await s.edges(ofEach: [p, q, r], predicate: nil, direction: .both, limitEach: 50)
            for id in [p, q, r] {
                let one = try await s.edges(of: id, predicate: nil, direction: .both, limit: 50)
                #expect(Set((each[id] ?? []).map(\.object)) == Set(one.map(\.object)))
                #expect((each[id] ?? []).count == one.count)
            }
        }
    }

    @Test func aPageOfLinksNeedsAFewReadsNotOnePerNeighbour() async throws {
        let f = try await FillFixture.make()
        let counted = CountingStore(f.g)
        let set = await MusicLinkMatrix.read(f.song1, store: counted)
        #expect(set.links.count > 3)
        #expect(counted.batchCalls >= 1)
        // The edges of the song and a few single lookups; every neighbour is named by the batch.
        #expect(counted.entityCalls <= 3, "single entity reads: \(counted.entityCalls)")
    }

    @Test func searchAndAnAlbumPageReadTheirEntitiesInBatches() async throws {
        let f = try await FillFixture.make()
        let searchStore = CountingStore(f.g)
        let found = await MusicSearchEntities.search("shankar jaikishan", store: searchStore)
        #expect(!found.groups.isEmpty && searchStore.batchCalls >= 1)
        let albumStore = CountingStore(f.g)
        let result = await MusicAlbumConnections.build(album: f.ost, store: albumStore)
        #expect(!result.shelves.isEmpty && albumStore.batchCalls >= 1)
        // A ceiling only: this small fixture has too few tiles to show the saving; the existing album and search tests check the results are unchanged.
        #expect(albumStore.entityCalls <= 12, "single entity reads on an album page: \(albumStore.entityCalls)")
    }
}
