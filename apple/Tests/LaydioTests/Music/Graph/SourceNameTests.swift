import Foundation
import Testing
@testable import Laydio

@Suite("Source names: providers and the graph agree") struct SourceNameTests {
    @Test func theRealProviderIdsFoldIntoTheCatalogueFamily() {
        for id in ["jiosaavn", "itunes", "ytmusic", "deezer", "spotify", "audius"] {
            #expect(MusicSourceFamily.of(MusicSourceID(id)) == "catalogue", "\(id)")
        }
        #expect(MusicSourceFamily.of("appleMusic") == "catalogue")
        #expect(MusicSourceFamily.of("ytMusic") == "catalogue")
    }

    @Test func threeCataloguesRepeatingOneCreditAreOneWitness() {
        func claim(_ s: String) -> MusicProvenance { MusicProvenance(source: MusicSourceID(s), score: 0.9) }
        let r = MusicEdgeAggregator.aggregate(predicate: .composedBy, facts: [claim("jiosaavn"), claim("itunes"), claim("ytmusic")])
        #expect(abs(r.confidence - 0.9) < 0.001)
    }

    @Test func providersShowUnderTheirOwnNames() {
        #expect(MusicSourceNames.display(MusicSourceID("itunes")) == "Apple Music")
        #expect(MusicSourceNames.display(MusicSourceID("ytmusic")) == "YouTube Music")
        #expect(MusicSourceNames.display(MusicSourceID("ytMusic")) == "YouTube Music")
    }

    @Test func anOldStoredNameIsReadBackAsTheProviderId() throws {
        let old = try JSONDecoder().decode(MusicSourceID.self, from: Data("\"appleMusic\"".utf8))
        #expect(old.rawValue == "itunes")
    }
}
