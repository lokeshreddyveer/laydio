import Testing
import Foundation
@testable import Laydio

@Suite("Similarity: resolving candidates") struct SimilarityResolveTests {
    private final class Gauge: @unchecked Sendable {
        private let lock = NSLock(); private var now = 0, peak = 0
        func enter() { lock.lock(); now += 1; peak = max(peak, now); lock.unlock() }
        func leave() { lock.lock(); now -= 1; lock.unlock() }
        var highest: Int { lock.lock(); defer { lock.unlock() }; return peak }
    }

    private struct Source: MusicMetadataProvider {
        var info: MusicProviderInfo
        var capabilities: MusicCapabilities = [.search, .tracks]
        let gauge: Gauge
        let known: [String: String]       // title -> artist
        init(id: String, gauge: Gauge, known: [String: String]) { info = MusicProviderInfo(id: id, name: id, summary: ""); self.gauge = gauge; self.known = known }
        func searchTracks(_ query: String, page: MusicPagination?) async throws -> MusicPage<MusicTrack> {
            gauge.enter(); defer { gauge.leave() }
            try await Task.sleep(nanoseconds: 20_000_000)
            let hits = known.filter { query.hasPrefix($0.key) }.map { MusicTrack(id: $0.key, providerID: info.id, title: $0.key, durationMs: 1000, artists: [MusicArtistRef(id: "", name: $0.value)]) }
            return MusicPage(items: hits)
        }
    }

    private func candidate(_ title: String, _ artist: String) -> MusicSimilarCandidate {
        MusicSimilarCandidate(title: title, artist: artist, mbid: nil, score: 1, origin: .lastFMTrack)
    }

    @Test func candidatesAreLookedUpAFewAtATimeAndKeepTheirOrder() async {
        let gauge = Gauge()
        var known: [String: String] = [:]
        let wanted = (0..<12).map { "Quite Distinct Title Number \($0)" }
        for t in wanted { known[t] = "The Artist" }
        let source = Source(id: "s", gauge: gauge, known: known)
        let service = MusicSimilarityService()
        let found = await service.resolve(wanted.map { candidate($0, "The Artist") }, using: [source], limit: 12)
        #expect(found.map(\.title) == wanted)
        #expect(gauge.highest > 1 && gauge.highest <= MusicSimilarityService.resolveParallelism, "peak \(gauge.highest)")
    }

    @Test func theLimitAndTheFirstSourceThatKnowsTheSongStillApply() async {
        let gauge = Gauge()
        let first = Source(id: "a", gauge: gauge, known: ["Alpha Song Of Note": "Some Band"])
        let second = Source(id: "b", gauge: gauge, known: ["Alpha Song Of Note": "Some Band", "Beta Song Of Note": "Some Band", "Gamma Song Of Note": "Some Band"])
        let service = MusicSimilarityService()
        let list = ["Alpha Song Of Note", "Beta Song Of Note", "Gamma Song Of Note"].map { candidate($0, "Some Band") }
        let found = await service.resolve(list, using: [first, second], limit: 2)
        #expect(found.map(\.title) == ["Alpha Song Of Note", "Beta Song Of Note"])
        #expect(found.first?.providerID == "a" && found.last?.providerID == "b")
    }

    @Test func theSameSongNamedInTwoWavesIsKeptOnce() async {
        let gauge = Gauge()
        let title = "Repeated Song Of Note"
        let source = Source(id: "s", gauge: gauge, known: [title: "The Band"])
        let service = MusicSimilarityService()
        let list = Array(repeating: candidate(title, "The Band"), count: 6)    // more than one wave
        let found = await service.resolve(list, using: [source], limit: 12)
        #expect(found.count == 1)
    }
}
