import Foundation

/// Locations on disk, following Apple's Application Support / Caches conventions.
///
///     ~/Library/Application Support/Laydio/{Music,Logs}
///     ~/Library/Caches/Laydio/{Music,Artwork}
final class StorageService: Sendable {
    static let shared = StorageService()

    static var applicationSupport: URL {
        // Isolated processes (tests, automation: see `TestIsolation`) use a throwaway folder, never the person's real data. The name starts with "laydio-" so the runner's cleanup removes it.
        if TestIsolation.isIsolated {
            return TestIsolation.contain(TestIsolation.reusableFolder() ?? FileManager.default.temporaryDirectory.appendingPathComponent("laydio-appsupport-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true))
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Laydio", isDirectory: true)
    }

    static var caches: URL {
        if TestIsolation.isIsolated { return TestIsolation.contain(FileManager.default.temporaryDirectory.appendingPathComponent("laydio-caches-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)) }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Laydio", isDirectory: true)
    }

    /// The user's Caches folder itself (a few caches live beside the app's own folder, not in it). Throwaway while isolated.
    static var userCaches: URL {
        if TestIsolation.isIsolated { return TestIsolation.contain(FileManager.default.temporaryDirectory.appendingPathComponent("laydio-usercaches-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)) }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// Application and stall logs. Under `Laydio/Logs` normally, so nothing moves.
    static var logs: URL { applicationSupport.appendingPathComponent("Logs", isDirectory: true) }

    @discardableResult
    static func ensure(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func directorySize(_ url: URL) -> Int64 {
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let u as URL in e { total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return total
    }

    func cacheSize() -> Int64 { directorySize(Self.caches) }

    func formatBytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
}
