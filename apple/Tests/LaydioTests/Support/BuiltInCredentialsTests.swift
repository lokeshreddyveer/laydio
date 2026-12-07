import Testing
@testable import Laydio

@Suite("Built-in credentials are classified; scrambling is not treated as security")
struct BuiltInCredentialsTests {
    @Test func onlyTheLastFMSharedSecretIsConfidential() {
        #expect(BuiltInCredentials.all.filter { $0.kind == .confidentialSecret }.map { "\($0.service) \($0.name)" } == ["Last.fm shared secret"])
        for s in ["TMDB", "AcoustID", "Setlist.fm", "Last.fm"] { #expect(BuiltInCredentials.all.contains { $0.service == s && $0.kind == .publicIdentifier }, "\(s)") }
    }

    @Test func everyEntrySaysWhyItIsAcceptableToShip() {
        #expect(BuiltInCredentials.all.allSatisfy { !$0.note.isEmpty })
    }
}
