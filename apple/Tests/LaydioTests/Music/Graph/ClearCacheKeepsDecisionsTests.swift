import Foundation
import Testing
@testable import Laydio

private typealias T = GraphTestSupport

@Suite("Clearing the metadata cache keeps what the person decided") struct ClearCacheKeepsDecisionsTests {
    @Test func aRetractedCreditStaysRetractedAndPinnedSongsStayFindable() async throws {
        let (s, dir) = T.makeStore(); defer { T.cleanup(dir) }
        let ids = try await s.upsert([T.recording("Kept Song", uid: "p:kept"), T.person("Some Composer"), T.recording("Cached Song", uid: "p:cached")]).map(\.id)
        let key = MusicEdgeKey(subject: ids[0], predicate: .composedBy, object: ids[1], qualifier: "")
        _ = try await s.addEdge(MusicEdge(subject: ids[0], predicate: .composedBy, object: ids[1]), provenance: T.claim("jiosaavn"))
        try await s.retractEdge(key)
        try await s.setPinned(ids[0], true)
        try await s.clearCache()
        #expect(try await s.search("Kept Song").map(\.id).contains(ids[0]))
        #expect(try await s.search("Cached Song").isEmpty)
        let facts = try await s.facts(for: key)
        #expect(facts.contains { $0.userOverride && $0.stance == .contradicts })
        #expect(!facts.contains { $0.source.rawValue == "jiosaavn" })
    }
}

@Suite("Recommendation cache key") struct RecommendationKeyTests {
    @Test func twoDifferentExcludeSetsOfOneSizeDoNotShareAnEntry() {
        let a = MusicEntityID(kind: .recording, token: "a"), b = MusicEntityID(kind: .recording, token: "b")
        var one = MusicRecContext(), two = MusicRecContext()
        one.exclude = [a]; two.exclude = [b]
        #expect(one.configSignature(affinityRevision: 1, kinds: [.recording], limit: 5) != two.configSignature(affinityRevision: 1, kinds: [.recording], limit: 5))
        one.recentlyShown = [a]; two.recentlyShown = [b]
        #expect(one.configSignature(affinityRevision: 1, kinds: [.recording], limit: 5) != two.configSignature(affinityRevision: 1, kinds: [.recording], limit: 5))
    }

    @Test func aWriteToTheGraphChangesTheKey() async throws {
        let g = MusicInMemoryGraph()
        let before = try await g.graphRev()
        _ = try await g.upsert(T.recording("New", uid: "p:new"))
        #expect(try await g.graphRev() > before)
    }
}
