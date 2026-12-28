import Foundation

/// The engine as a host app sees it: start, list and switch sources, search, and turn a track into a playable stream.
@MainActor final class LaydioEngine {
    static let shared = LaydioEngine()

    let registry = MusicRegistry()
    private(set) lazy var library = MusicLibrary(directory: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Laydio", isDirectory: true))
    private lazy var resolver = MusicStreamResolver(registry: registry)
    private var started = false
    /// The play queue: the same value logic the iPhone app plays from. Hosts only supply the audio.
    var queue = MusicQueue()
    /// True while a fetch for endless playback is under way, so a second Next tap does not start (and add) another batch.
    var fetchingAutoplay = false
    var advanceSerial = 0

    struct Source: Codable, Sendable { var id: String; var name: String; var enabled: Bool }
    struct SearchAnswer: Codable, Sendable { var tracks: [MusicTrack]; var failed: [String] }

    /// Sources that need no account or server of the person's own.
    private static let firstRun = ["audius", "jiosaavn", "soundcloud", "youtube-music"]

    func start(directory: URL? = nil) {
        guard !started else { return }
        started = true
        if let directory { library = MusicLibrary(directory: directory.appendingPathComponent("Library", isDirectory: true)) }
        MusicCatalogRuntime.shared.install(registry: registry, library: library)
        registry.register(AudiusProvider())
        registry.register(SoundCloudProvider())
        registry.register(JioSaavnProvider())
        registry.register(ITunesProvider(country: { MusicCatalogRuntime.shared.country }))
        registry.register(YouTubeMusicProvider())
        YouTubeMusicBuiltIns.register(into: registry)
        registry.register(PipedProvider())
        registry.register(InvidiousProvider())
        registry.register(SubsonicProvider())
        if registry.metadata.isEmpty {
            for id in Self.firstRun where registry.provider(id: id) != nil { registry.setEnabled(true, id: id, reason: .setup) }
        }
    }

    func sources() -> [Source] {
        registry.all.map { Source(id: $0.id, name: $0.info.name, enabled: registry.isEnabled($0.id)) }
    }

    func setSource(_ id: String, enabled: Bool) { registry.setEnabled(enabled, id: id) }

    /// Songs from every switched-on source, taken in turns so one source does not fill the top of the list.
    func search(_ query: String) async -> SearchAnswer {
        let providers = registry.metadata
        var found = [String: [MusicTrack]]()
        var failed: [String] = []
        await withTaskGroup(of: (String, [MusicTrack]?).self) { group in
            for provider in providers {
                group.addTask { (provider.id, try? await provider.searchTracks(query, page: nil).items) }
            }
            for await (id, tracks) in group {
                if let tracks { found[id] = tracks } else { failed.append(id) }
            }
        }
        var lists = providers.compactMap { found[$0.id] }.map { ArraySlice($0) }
        var merged: [MusicTrack] = []
        while lists.contains(where: { !$0.isEmpty }) {
            for i in lists.indices where !lists[i].isEmpty { merged.append(lists[i].removeFirst()) }
        }
        return SearchAnswer(tracks: merged, failed: failed.sorted())
    }

    func stream(for track: MusicTrack) async throws -> MusicStream {
        try await resolver.resolve(track, quality: .high)
    }
}
