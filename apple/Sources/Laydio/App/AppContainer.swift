import Foundation
import Observation

/// The long-lived services Laydio builds once at launch and hands to its screens.
@MainActor @Observable
final class AppContainer {
    /// Followed podcast shows and their feeds.
    let podcasts: PodcastService
    /// Lazy artwork loading for covers outside Music's own artwork pipeline (podcast shows and episodes).
    let artwork: ArtworkService?

    init(podcasts: PodcastService = PodcastService(defaults: .app, store: PodcastFeedStore()), artwork: ArtworkService? = ArtworkService(cache: ImageCache(root: StorageService.caches, http: HTTPClient()))) {
        self.podcasts = podcasts
        self.artwork = artwork
    }
}
