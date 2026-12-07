import Foundation
import Testing
@testable import Laydio

/// A body served in pieces by a URLProtocol stub, so the stream is tested on a real URLSession data task without the network.
private final class ChunkStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var piece = 64 * 1024
    nonisolated(unsafe) static var failAfter: Int?
    nonisolated(unsafe) static var seenURLs: [URL] = []
    nonisolated(unsafe) static var stopped = false
    private var cancelled = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.seenURLs.append(request.url!)
        let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": "\(Self.body.count)"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        let body = Self.body, piece = Self.piece, failAfter = Self.failAfter
        DispatchQueue.global().async { [self] in
            var at = 0
            while at < body.count {
                if cancelled { return }
                if let failAfter, at >= failAfter {
                    // URLSession can act on a failure before it has handed over the chunks sent just ahead of it; a real dropped connection delivers what arrived first, so let those settle.
                    Thread.sleep(forTimeInterval: 0.15)
                    client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)); return
                }
                let end = min(body.count, at + piece)
                client?.urlProtocol(self, didLoad: body.subdata(in: at..<end))
                at = end
            }
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() { cancelled = true; Self.stopped = true }
}

@Suite("HTTP chunk stream: whole chunks, bounded, cancellable", .serialized)
struct HTTPChunkStreamTests {
    private func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [ChunkStub.self]
        return URLSession(configuration: c)
    }
    private func body(_ n: Int) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) }) }

    @Test func deliversEveryByteInOrder() async throws {
        ChunkStub.body = body(20 * 1024 * 1024 + 123); ChunkStub.piece = 64 * 1024; ChunkStub.failAfter = nil
        let started = Date()
        let (chunks, response) = try await HTTPChunkStream.open(URLRequest(url: URL(string: "https://stub.example/a")!), session: session())
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        var got = Data(); got.reserveCapacity(ChunkStub.body.count)
        for try await c in chunks { got.append(c) }
        let seconds = Date().timeIntervalSince(started)
        #expect(got == ChunkStub.body)
        print("HTTPChunkStream: 20 MB in \(String(format: "%.3f", seconds)) s")
    }

    @Test func leavingTheLoopEarlyCancelsTheTransfer() async throws {
        ChunkStub.body = body(8 * 1024 * 1024); ChunkStub.piece = 16 * 1024; ChunkStub.failAfter = nil; ChunkStub.stopped = false
        do {
            let (chunks, _) = try await HTTPChunkStream.open(URLRequest(url: URL(string: "https://stub.example/b")!), session: session())
            var n = 0
            for try await c in chunks { n += c.count; if n >= 100_000 { break } }
            #expect(n >= 100_000 && n < ChunkStub.body.count)
        }
        for _ in 0..<50 where !ChunkStub.stopped { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(ChunkStub.stopped)
    }

    @Test func aDroppedConnectionIsAnError() async throws {
        ChunkStub.body = body(1_000_000); ChunkStub.piece = 32 * 1024; ChunkStub.failAfter = 300_000
        let (chunks, _) = try await HTTPChunkStream.open(URLRequest(url: URL(string: "https://stub.example/c")!), session: session())
        var n = 0
        await #expect(throws: (any Error).self) { for try await c in chunks { n += c.count } }
        #expect(n >= 300_000 && n < 1_000_000)
    }

    @Test func theClientAsksPublicPlainAddressesOverHTTPS() async throws {
        ChunkStub.body = Data("ok".utf8); ChunkStub.piece = 1024; ChunkStub.failAfter = nil; ChunkStub.seenURLs = []
        let (chunks, _) = try await HTTPChunkStream.open(TransportSecurity.secured(URLRequest(url: URL(string: "http://feeds.example.com/x")!)), session: session())
        var got = Data(); for try await c in chunks { got.append(c) }
        #expect(got == Data("ok".utf8))
        #expect(ChunkStub.seenURLs.last?.scheme == "https")
    }
}
