import Foundation

/// The address of the community lyrics service. It is not kept in the source: like the built-in keys it is generated from the owner's key folder
/// (Scripts/gen-builtin-key.py) as scrambled bytes, so a build without that file has no community lyrics and every other lyrics source still works.
enum BuiltInCommunityLyrics {
    /// Tests never reach the service: while a test bundle is loaded the address is a placeholder that does not resolve.
    private static let underTest = Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") } || ProcessInfo.processInfo.arguments.contains { $0.contains(".xctest") }

    /// True when this build carries the address (or tests are running, which use stand-in transports).
    static var isAvailable: Bool { underTest || realAddress() != nil }

    static func address() -> URL {
        if !underTest, let real = realAddress() { return real }
        return URL(string: "https://community-lyrics.invalid")!
    }

    private static func realAddress() -> URL? {
        #if LAYDIO_BUILTIN_COMMUNITY_LYRICS
        guard let text = BuiltInTMDB.assemble(chunks: GeneratedCommunityLyrics.chunks, order: GeneratedCommunityLyrics.order, mask: GeneratedCommunityLyrics.mask) else { return nil }
        return URL(string: text)
        #else
        return nil
        #endif
    }
}
