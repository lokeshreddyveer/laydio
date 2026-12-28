import Foundation
import Testing
@testable import Laydio

@Suite("Errors across the C interface")
struct ErrorEnvelopeTests {
    private func parse(_ error: Error) -> (error: String, kind: String)? {
        guard let data = MusicErrorEnvelope.json(for: error).data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let e = o["error"], let k = o["kind"] else { return nil }
        return (e, k)
    }

    @Test func everyFailureIsJsonWithWordsAndAKind() {
        let cases: [(Error, String)] = [
            (MusicError.unsupported("a missing argument"), "unsupported"),
            (MusicError.notFound, "notFound"),
            (MusicError.network("no source answered"), "network"),
            (MusicError.refused("Token invalid."), "refused"),
            (MusicError.notSignedIn("Spotify"), "notSignedIn"),
            (CancellationError(), "cancelled"),
            (URLError(.notConnectedToInternet), "other")
        ]
        for (error, kind) in cases {
            let parsed = parse(error)
            #expect(parsed != nil)
            #expect(parsed?.kind == kind)
            #expect(parsed?.error.isEmpty == false)
        }
    }

    @Test func internalNamesDoNotReachThePerson() {
        let text = parse(MusicError.unsupported("a missing argument"))?.error ?? ""
        #expect(!text.contains("unsupported("))
        #expect(!text.contains("a missing argument"))
    }

    @Test func aSentenceCarriedInTheCaseIsKept() {
        #expect(parse(MusicError.refused("Token invalid."))?.error == "Token invalid.")
        #expect(parse(MusicError.unsupported("Enter your Last.fm API key and secret first."))?.error == "Enter your Last.fm API key and secret first.")
    }

    @Test func theScrobbleServicesOwnWordsReachThePerson() {
        #expect(parse(ScrobbleSendError.refused("Token invalid."))?.error == "Token invalid.")
        #expect(parse(LastFMAPIError(code: 10, message: "Invalid API key"))?.error == "Invalid API key")
        #expect(parse(LastFMAPIError(code: 10, message: "Invalid API key"))?.kind == "refused")
    }
}
