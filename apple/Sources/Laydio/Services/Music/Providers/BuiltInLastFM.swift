import Foundation

/// The optional Last.fm application key (a public identifier) and shared secret (a confidential secret a client app cannot truly keep) built into the
/// app; see `BuiltInCredentials` for what each is. Stored as scrambled bytes, which is not protection. A person's own keys, when entered in Settings, always win.
/// A build without the generated files simply has no built-in keys, and Last.fm then needs the person's own.
enum BuiltInLastFM {
    /// Tests never use the built-in keys, whatever the build contains.
    private static let underTest = Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }
        || ProcessInfo.processInfo.arguments.contains { $0.contains(".xctest") }

    static var isAvailable: Bool { apiKey() != nil && sharedSecret() != nil }

    static func apiKey() -> String? {
        if underTest { return nil }
        #if LAYDIO_BUILTIN_LASTFM
        return BuiltInTMDB.assemble(chunks: GeneratedLastFM.chunks, order: GeneratedLastFM.order, mask: GeneratedLastFM.mask)
        #else
        return nil
        #endif
    }

    static func sharedSecret() -> String? {
        if underTest { return nil }
        #if LAYDIO_BUILTIN_LASTFM_SECRET
        return BuiltInTMDB.assemble(chunks: GeneratedLastFMSecret.chunks, order: GeneratedLastFMSecret.order, mask: GeneratedLastFMSecret.mask)
        #else
        return nil
        #endif
    }
}
