import Foundation

/// ListenBrainz for the Android and Windows apps, with the iPhone's client and its rule for what counts as a listen. The host keeps the
/// person's token in the platform's secure storage and hands it in with each call; the engine never writes it anywhere.
extension LaydioEngine {
    struct ScrobbleAnswer: Encodable, Sendable { var user: String?; var sent: Bool }

    /// Holds the token for the length of one call.
    private final class OneCallSecrets: ScrobbleSecretStore, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: String]
        init(token: String) { items = [ListenBrainzClient.tokenAccount: token] }
        func read(_ account: String) -> String? { lock.withLock { items[account] } }
        func write(_ value: String, account: String) { lock.withLock { items[account] = value } }
        func remove(_ account: String) { lock.withLock { _ = items.removeValue(forKey: account) } }
    }

    func scrobbleCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        let token = (a.query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var client = ListenBrainzClient(store: OneCallSecrets(token: token))
        client.clientVersion = "0.1"
        switch method {
        case "listenbrainz.connect":
            return ScrobbleAnswer(user: try await client.connect(token: token, server: ""), sent: false)
        case "listenbrainz.listen":
            let t = try need(a.track)
            let playedMs = a.ms ?? 0
            let info = ScrobbleTrackInfo(t)
            let point = ScrobbleThreshold.firePoint(durationSeconds: info.durationMs > 0 ? Double(info.durationMs) / 1000 : nil, config: MusicScrobbleConfig())
            guard !token.isEmpty, let point, Double(playedMs) / 1000 >= point else { return ScrobbleAnswer(user: nil, sent: false) }
            let clean = MusicTrackCleaner.clean(info, ScrobbleCleanSettings())
            let payload = ScrobblePayloadTrack(artist: clean.artist, title: clean.title, album: clean.album, durationMs: info.durationMs, isrc: t.isrc, originURL: nil)
            try await client.listen(payload, start: Date().addingTimeInterval(-Double(playedMs) / 1000))
            return ScrobbleAnswer(user: nil, sent: true)
        default: throw MusicError.unsupported(method)
        }
    }
}
