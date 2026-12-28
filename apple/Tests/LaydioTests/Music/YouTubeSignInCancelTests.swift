import Foundation
import Testing
@testable import Laydio

private struct NoNetwork: MusicHTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}

@MainActor
@Suite("YouTube sign-in: cancel")
struct YouTubeSignInCancelTests {
    @Test func cancellingMarksTheAttemptAndDropsTheFinishCallback() {
        let session = YouTubeMusicSessionImpl(visitorData: "CgtANON")
        let provider = YouTubeMusicFullProvider(http: MusicHTTP(transport: NoNetwork()), session: session)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("signin-cancel-" + UUID().uuidString)
        let store = YouTubeMusicAccountStore(directory: dir, secrets: YTMMemorySecretStore())
        let manager = YouTubeMusicAccountManager(provider: provider, session: session, store: store, keepAlive: false)
        let model = YouTubeSignInModel(manager: manager, addAccount: false)
        var finished = false
        model.onFinished = { finished = true }
        model.cancel()
        #expect(model.isCancelled)
        #expect(model.onFinished == nil)
        #expect(!finished)
    }
}
