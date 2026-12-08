// Features that exist only on Apple platforms, as the shared code sees them elsewhere.
import Foundation
#if !canImport(Darwin)
/// Global hotkeys are a Mac feature.
enum MusicGlobalHotkeyAction {
    static var defaultBindings: [String: String] { [:] }
}

extension ExploreLiveCollectionLoader {
    func spotifyEditorialCollections() async -> [ExploreCollection] { [] }
}
#endif

#if !canImport(Darwin)
/// Android's and Windows' players open WebM and Opus themselves, so no stream is routed to a separate decoder.
enum MusicOpusRouting {
    static var isAvailable: Bool { true }
    static func declaresOpusContainer(_ s: MusicStream) -> Bool { false }
}

/// Only the request size is shared; the loopback proxy itself is Apple-only.
enum MusicProxyChunker {
    static let chunkBytes: Int64 = 4 * 1_048_576
}
#endif

#if !canImport(Darwin)
/// Sync goes through iCloud Drive, which these platforms do not have, so nothing is read or written.
struct MusicSyncIO: Sendable {
    let folder: URL
    func readRemote(kinds: [String], excluding me: String) -> [String: [MusicSyncMap]] { [:] }
    @discardableResult func write(_ file: MusicSyncFile) -> Bool { false }
}
#endif

#if !canImport(Darwin)
@MainActor final class MusicICloudDrive {
    static func folder() async -> URL? { nil }
    func watch(_ changed: @escaping @MainActor () -> Void) {}
    func stop() {}
}
#endif
