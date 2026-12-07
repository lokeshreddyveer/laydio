import Foundation

/// The app's own AcoustID application key: a public identifier (see `BuiltInCredentials`), stored as scrambled bytes (Scripts/gen-builtin-key.py), which is not
/// protection. It is kept out of logs and the source. A key saved in the Keychain wins over it; a build without the generated file has none.
enum BuiltInAcoustID {
    private static let underTest = Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }
        || ProcessInfo.processInfo.arguments.contains { $0.contains(".xctest") }

    static func applicationKey() -> String? {
        if underTest { return nil }
        #if LAYDIO_BUILTIN_ACOUSTID
        return BuiltInTMDB.assemble(chunks: GeneratedAcoustID.chunks, order: GeneratedAcoustID.order, mask: GeneratedAcoustID.mask)
        #else
        return nil
        #endif
    }
}
