import Foundation

/// What each credential built into the app is, so no code treats a public identifier as a secret or the other way round.
///
/// Built-in values are stored as scrambled bytes (Scripts/gen-builtin-key.py). That keeps them out of plain-text searches of the source and the
/// binary; it is NOT protection. Anyone with the app can recover every built-in value, so:
/// - a **public identifier** names the app to a service (rate limits are per app). Shipping it is normal and expected; abuse costs quota, not accounts.
/// - a **confidential secret** proves something to a service. A client app cannot keep one: it is accepted only where the service itself expects
///   desktop and mobile apps to carry it, and it never protects a person's account (each person still signs in themselves).
/// A person's own key or secret entered in Settings always wins over the built-in one and is stored in the Keychain, never in preferences.
enum BuiltInCredentials {
    enum Kind: String, Sendable { case publicIdentifier, confidentialSecret }

    struct Entry: Sendable {
        let service: String
        let name: String
        let kind: Kind
        /// Why this kind is acceptable to ship.
        let note: String
    }

    static let all: [Entry] = [
        Entry(service: "TMDB", name: "API read access token", kind: .publicIdentifier,
              note: "Read-only, rate-limited per app; grants no access to any person's account."),
        Entry(service: "AcoustID", name: "application key", kind: .publicIdentifier,
              note: "Client key for fingerprint lookups; AcoustID documents it as an application identifier."),
        Entry(service: "Setlist.fm", name: "API key", kind: .publicIdentifier,
              note: "Read-only, rate-limited per app."),
        Entry(service: "Last.fm", name: "API key", kind: .publicIdentifier,
              note: "Identifies the app in every Last.fm request."),
        Entry(service: "Last.fm", name: "shared secret", kind: .confidentialSecret,
              note: "Signs requests. Last.fm's desktop/mobile auth flow requires the app to hold it; scrobbling still needs each person's own Last.fm sign-in, so it cannot act for anyone."),
    ]

    static func kind(service: String, name: String) -> Kind? { all.first { $0.service == service && $0.name == name }?.kind }
}
