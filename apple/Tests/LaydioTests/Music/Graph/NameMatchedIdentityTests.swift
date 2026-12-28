import Foundation
import Testing
@testable import Laydio

private typealias T = GraphTestSupport

@Suite("A Wikidata id found by name") struct NameMatchedIdentityTests {
    @Test func anIdAlreadyOwnedByAnotherPersonDoesNotJoinTwoPeople() async throws {
        let rig = ResolverRig()
        let a = try await rig.store.upsert(T.person("Same Name", ids: [ExternalID(.wikidata, "Q1")])).id
        let b = try await rig.store.upsert(T.person("Same Name")).id
        await MusicPersonIdentityLink.remember(qid: "Q1", person: b, name: "Same Name", isGroup: false, year: nil, hasWikidata: false, resolver: rig.resolver)
        #expect(try await rig.store.resolve(a) == a)
        #expect(try await rig.store.resolve(b) == b)
        #expect(!(try await rig.store.externalIDs(of: b).contains(ExternalID(.wikidata, "Q1"))))
    }

    @Test func aFreeIdIsRecordedAsTheAppsOwnMatch() async throws {
        let rig = ResolverRig()
        let b = try await rig.store.upsert(T.person("Someone")).id
        await MusicPersonIdentityLink.remember(qid: "Q77", person: b, name: "Someone", isGroup: false, year: nil, hasWikidata: false, resolver: rig.resolver)
        #expect(try await rig.store.externalIDs(of: b).contains(ExternalID(.wikidata, "Q77")))
    }
}

@Suite("MusicBrainz discography of a band") struct GroupDiscographyTests {
    @Test func theAlbumsAreLinkedToTheBandNotDropped() async throws {
        let rig = ResolverRig(routes: false)
        rig.transport.route("release-group?artist=", "mb_release_group_search_awaara.json")
        let band = try await rig.store.upsert(MusicEntityDraft(kind: .group, name: "Some Band", externalIDs: [ExternalID(.mbid, "7289724b-e9a0-4bfe-8bd5-6d37fc013c42")])).id
        _ = await rig.resolver.enrichPerson(band)
        let linked = try await rig.store.edges(of: band, predicate: .performedBy, direction: .incoming, limit: 50)
        #expect(!linked.isEmpty)
    }
}

@Suite("Joining two people with one name") struct UnifyPeopleTests {
    private func setup(creditBoth: Bool, onAlbum: Bool = false) async throws -> (ResolverRig, MusicEntityID, MusicEntityID) {
        let rig = ResolverRig(routes: false)
        let s = rig.store
        let ids = try await s.upsert([
            T.recording("Some Song", uid: "p:song"),
            T.person("Same Name", ids: [T.provider("p:artist")]),
            T.person("Same Name", ids: [ExternalID(.mbid, "11111111-2222-3333-4444-555555555555")]),
            MusicEntityDraft(kind: .release, name: "Some Album", externalIDs: [ExternalID(.mbid, "aaaaaaaa-2222-3333-4444-555555555555")]),
            MusicEntityDraft(kind: .album, name: "Some Album", externalIDs: [ExternalID(.mbid, "bbbbbbbb-2222-3333-4444-555555555555")]),
        ]).map(\.id)
        let (song, local, remote, release, album) = (ids[0], ids[1], ids[2], ids[3], ids[4])
        func claim(_ e: MusicEdge) -> MusicEdgeClaim { MusicEdgeClaim(e, T.claim("jiosaavn")) }
        _ = try await s.addEdges([
            claim(MusicEdge(subject: song, predicate: .performedBy, object: local, role: .performer)),
            claim(MusicEdge(subject: song, predicate: .performedBy, object: remote, role: .performer)),
            claim(MusicEdge(subject: song, predicate: .trackOn, object: release)),
            claim(MusicEdge(subject: release, predicate: .editionOf, object: album)),
            claim(MusicEdge(subject: onAlbum ? album : release, predicate: .performedBy, object: local, role: .performer)),
        ] + (creditBoth ? [claim(MusicEdge(subject: onAlbum ? album : release, predicate: .performedBy, object: remote, role: .performer))] : []))
        await rig.resolver.unifyPeople(recording: song)
        return (rig, local, remote)
    }

    @Test func aReleaseCreditedToOnlyOneOfThemIsNotASharedRelease() async throws {
        let (rig, local, remote) = try await setup(creditBoth: false)
        let l = try await rig.store.resolve(local), r = try await rig.store.resolve(remote)
        #expect(l != r)
    }

    @Test func aReleaseWhoseAlbumIsCreditedToBothCountsAsShared() async throws {
        // MusicBrainz credits the album (release group), not each release of it.
        let (rig, local, remote) = try await setup(creditBoth: true, onAlbum: true)
        #expect(try await rig.store.resolve(local) == rig.store.resolve(remote))
    }

    @Test func aReleaseCreditedToBothCountsAsShared() async throws {
        let (rig, local, remote) = try await setup(creditBoth: true)
        let l = try await rig.store.resolve(local), r = try await rig.store.resolve(remote)
        #expect(l == r)
    }
}

@Suite("Wikipedia info memory") struct WikiInfoMemoryBoundTests {
    @Test func theMemoryNeverGrowsPastItsLimit() async {
        let loader = MusicPersonWikiInfoLoader()
        for i in 0..<(MusicPersonWikiInfoLoader.memoryLimit + 40) { await loader.remember("k\(i)", nil, at: Date(timeIntervalSince1970: Double(i))) }
        #expect(await loader.rememberedCount == MusicPersonWikiInfoLoader.memoryLimit)
        await loader.remember("k0", nil, at: Date(timeIntervalSince1970: 1_000_000))
        #expect(await loader.rememberedCount == MusicPersonWikiInfoLoader.memoryLimit)
    }
}

@Suite("Wikidata labels become a bounded set of aliases") struct WikidataLabelAliasTests {
    @Test func aFamousItemDoesNotFloodTheAliasTable() throws {
        var labels: [String: Any] = ["en": ["language": "en", "value": "Some Film"]]
        for i in 0..<60 { let code = String(format: "x%02d", i); labels[code] = ["language": code, "value": "Title \(i)"] }
        let json: [String: Any] = ["entities": ["Q5": ["labels": labels, "claims": ["P31": []]]]]
        let data = try JSONSerialization.data(withJSONObject: json)
        let batch = try #require(MusicWikidataParser.item(data, qid: "Q5", kind: .film, people: [:]))
        let aliases = batch.drafts.first?.entity.aliases ?? []
        #expect(aliases.count == 12)
        #expect(aliases.first?.lang == "x00")   // a fixed order, so the same item always keeps the same labels
    }
}
