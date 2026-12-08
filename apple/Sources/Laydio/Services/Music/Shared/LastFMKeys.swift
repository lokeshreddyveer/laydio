import Foundation

/// Where the Last.fm application key lives for read-only calls (similar artists, tags) that need no session.
enum LastFMKeys {
    typealias Pair = (key: String, secret: String)

    /// The app's built-in application, or nil in tests and in builds without it.
    static func builtIn() -> Pair? {
        guard let k = BuiltInLastFM.apiKey(), let s = BuiltInLastFM.sharedSecret(), !k.isEmpty, !s.isEmpty else { return nil }
        return (k, s)
    }

    /// The person's own key if they entered one (in Settings, or with their own sign-in), otherwise the built-in application.
    /// `secret` is nil only when no secret is available for the key found.
    static func current(store: any ScrobbleSecretStore = ScrobbleKeychainStore(), builtIn: () -> Pair? = LastFMKeys.builtIn) -> (apiKey: String, secret: String?)? {
        if let own = LastFMClient(store: store).appKeys() { return (own.key, own.secret) }
        if let b = builtIn() { return (b.key, b.secret) }
        return nil
    }
}
