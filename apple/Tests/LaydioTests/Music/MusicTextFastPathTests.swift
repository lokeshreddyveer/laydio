import Testing
import Foundation
@testable import Laydio

// The ASCII path of MusicText.normalize must give exactly what the full Unicode path gives, for every ASCII input.
@Suite("Music text: the ASCII path matches the full one") struct MusicTextFastPathTests {
    @Test func everyPrintableCharacterAndCommonTitles() {
        var samples = ["", " ", "Hello", "  Rock&Roll  ", "&", "a&", "&b", "Don't Stop", "It`s", "AC/DC", "Café", "Tum Hi Ho (From \"Aashiqui 2\")",
                       "Song - Remix [Live] 2024", "R.E.M.", "A  B\tC\nD", "99 Luftballons", "'quoted'", "-- --", "x&&y", "Mr. & Mrs."]
        samples += (32...126).map { String(UnicodeScalar(UInt8($0))) }
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<2000 {
            let n = Int.random(in: 0...24, using: &rng)
            samples.append(String((0..<n).map { _ in Character(UnicodeScalar(UInt8.random(in: 9...126, using: &rng))) }))
        }
        for s in samples where s.utf8.allSatisfy({ $0 < 0x80 }) {
            #expect(MusicText.asciiNormalize(s) == MusicText.unicodeNormalize(s), "\(s.debugDescription)")
        }
    }

    @Test func nonASCIIStillTakesTheFullPath() {
        #expect(MusicText.normalize("Café Del Mar") == "cafe del mar")
        #expect(MusicText.normalize("కాల") != MusicText.normalize("కల"))
    }
}
