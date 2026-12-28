import Foundation
import Observation

/// The long-lived services Laydio builds once at launch and hands to its screens.
@MainActor @Observable
final class AppContainer {
    /// Followed podcast shows and their feeds.
    let podcasts: PodcastService
    /// Lazy artwork loading for covers outside Music's own artwork pipeline (podcast shows and episodes).
    let artwork: ArtworkService?

    init(podcasts: PodcastService = PodcastService(defaults: .app, store: PodcastFeedStore()), artwork: ArtworkService? = ArtworkService(cache: ImageCache(root: AppContainer.imageCacheRoot(), http: HTTPClient()))) {
        self.podcasts = podcasts
        self.artwork = artwork
    }

    /// The pictures get a folder of their own: the cache trims and clears whatever sits in its root, and the rest of Caches/Laydio holds databases and feeds.
    /// Pictures saved by earlier versions directly under Caches/Laydio are removed once.
    nonisolated static func imageCacheRoot() -> URL {
        let caches = StorageService.caches
        for kind in ArtworkKind.allCases { try? FileManager.default.removeItem(at: caches.appendingPathComponent(kind.rawValue, isDirectory: true)) }
        return caches.appendingPathComponent("Images", isDirectory: true)
    }
}
