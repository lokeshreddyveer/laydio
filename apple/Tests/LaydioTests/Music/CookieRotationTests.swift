import Foundation
import Testing
@testable import Laydio

private struct SetCookieTransport: MusicHTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": "VISITOR_INFO1_LIVE=guest; Path=/; Domain=.youtube.com"])!
        return (Data(), r)
    }
}

private final class RecordingSession: YouTubeMusicSession, @unchecked Sendable {
    private let lock = NSLock(); private(set) var merged: [String] = []
    func snapshot() async -> YouTubeMusicSessionSnapshot { YouTubeMusicSessionSnapshot(visitorData: nil) }
    func updateVisitorData(_ value: String) async {}
    func merge(rotatedCookies: [(name: String, value: String)]) async { lock.withLock { merged += rotatedCookies.map(\.name) } }
    var names: [String] { lock.withLock { merged } }
}

@Suite("YouTube Music: cookie rotation") struct CookieRotationTests {
    private func send(cookie: String?) async throws -> [String] {
        let session = RecordingSession()
        var req = URLRequest(url: URL(string: "https://www.youtube.com/watch?v=x")!)
        if let cookie { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        _ = try await YTMCookieRotatingTransport(inner: SetCookieTransport(), session: session).data(for: req)
        return session.names
    }

    @Test func aGuestConsentCookieRequestDoesNotRotateTheAccountJar() async throws {
        #expect(try await send(cookie: "SOCS=CAI; CONSENT=PENDING+987").isEmpty)
        #expect(try await send(cookie: nil).isEmpty)
    }

    @Test func aSignedInRequestStillRotates() async throws {
        #expect(try await send(cookie: "SID=a; SAPISID=b; HSID=c") == ["VISITOR_INFO1_LIVE"])
        #expect(try await send(cookie: "__Secure-3PAPISID=b") == ["VISITOR_INFO1_LIVE"])
    }
}
