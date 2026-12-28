import Foundation
import Testing
@testable import Laydio

private typealias T = GraphTestSupport

@Suite("Nothing is written to the graph when it must not be") struct WriteGuardTests {
    private func batch(_ name: String) -> MusicClaimBatch {
        var b = MusicClaimBatch(source: .musicbrainz, license: .cc0, retrievedAt: Date())
        let ref = MusicDraftRef.external(.person, ExternalID(.mbid, "99999999-2222-3333-4444-555555555555"))
        b.drafts.append(MusicSourceDraft(ref, MusicEntityDraft(kind: .person, name: name, externalIDs: [ExternalID(.mbid, "99999999-2222-3333-4444-555555555555")])))
        return b
    }

    @Test func aLockedAppOrKidsProfileWritesNothing() async throws {
        let locked = ResolverRig(policy: MusicEnrichmentPolicy(consentGiven: { true }, sourceOn: { _ in true }, kidsOrLocked: { true }))
        _ = try await locked.resolver.ingest(batch("Locked Writer"))
        #expect(try await locked.store.search("Locked Writer").isEmpty)
        let open = ResolverRig()
        _ = try await open.resolver.ingest(batch("Open Writer"))
        #expect(try await open.store.search("Open Writer").count == 1)
    }

    private struct SlowFilm: MusicFilmSource {
        var onFetch: @Sendable () -> Void
        var source: MusicFilmInfo.Source { .tmdb }
        func film(for identity: MusicFilmIdentity) async throws -> MusicFilmInfo? {
            onFetch()
            var info = MusicFilmInfo(title: "Wiped Film", year: 2001, language: "hi", tmdbID: 5, wikidataID: nil, imdbID: nil, source: .tmdb)
            info.cast = [MusicFilmPerson(tmdbID: 1, wikidataID: nil, imdbID: nil, name: "Some Actor")]
            return info
        }
    }

    @Test func aFilmFetchedAcrossAWipeIsNotWrittenBack() async throws {
        let rig = ResolverRig()
        final class Counter: @unchecked Sendable { let l = NSLock(); var n = 0; func bump() { l.withLock { n += 1 } }; var value: Int { l.withLock { n } } }
        let wipes = Counter()
        let wrapped = MusicGraphWritingFilmSource(base: SlowFilm(onFetch: { wipes.bump() }), resolver: rig.resolver, wipeCount: { wipes.value })
        let identity = MusicFilmIdentity(title: "Wiped Film", year: 2001, language: "hi", evidence: .provider)
        _ = try await wrapped.film(for: identity)         // the "wipe" (counter step) happens while the fetch runs
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(try await rig.store.search("Wiped Film").isEmpty)
    }
}
