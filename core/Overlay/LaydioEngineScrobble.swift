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
        init() { items = [:] }
        func read(_ account: String) -> String? { lock.withLock { items[account] } }
        func write(_ value: String, account: String) { lock.withLock { items[account] = value } }
        func remove(_ account: String) { lock.withLock { _ = items.removeValue(forKey: account) } }
    }

    struct LastFMAnswer: Encodable, Sendable { var token: String? = nil, url: String? = nil, user: String? = nil, session: String? = nil; var sent = false }

    /// Last.fm with the person's own API key (`name`) and secret (`password`), as on iPhone. `id` is the sign-in token or the session.
    func lastFMCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        let client = LastFMClient(store: OneCallSecrets())
        client.setAppKeys(key: a.name ?? "", secret: a.password ?? "")
        guard let keys = client.appKeys() else { throw MusicError.unsupported("Enter your Last.fm API key and secret first.") }
        switch method {
        case "lastfm.start":
            let token = try await client.getToken()
            guard let url = LastFMClient.authURL(apiKey: keys.key, token: token) else { throw MusicError.network("Last.fm sent a bad address") }
            return LastFMAnswer(token: token, url: url.absoluteString)
        case "lastfm.finish":
            do {
                guard case .session(let user, let session) = try await client.getSession(token: try need(a.id)) else { throw MusicError.network("Last.fm sent a malformed session") }
                return LastFMAnswer(user: user, session: session)
            } catch let e as LastFMAPIError where e.code == 14 || e.code == 16 {
                return LastFMAnswer()   // not approved yet; the host asks again
            }
        case "lastfm.listen":
            let t = try need(a.track)
            let playedMs = a.ms ?? 0
            let info = ScrobbleTrackInfo(t)
            let point = ScrobbleThreshold.firePoint(durationSeconds: info.durationMs > 0 ? Double(info.durationMs) / 1000 : nil, config: MusicScrobbleConfig())
            guard let point, Double(playedMs) / 1000 >= point, client.storeSession(key: try need(a.id), user: "") else { return LastFMAnswer() }
            let clean = MusicTrackCleaner.clean(info, ScrobbleCleanSettings())
            try await client.scrobble(artist: clean.artist, title: clean.title, album: clean.album, start: Date().addingTimeInterval(-Double(playedMs) / 1000), durationMs: info.durationMs)
            return LastFMAnswer(sent: true)
        default: throw MusicError.unsupported(method)
        }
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
