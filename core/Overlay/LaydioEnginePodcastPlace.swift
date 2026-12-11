import Foundation

/// Where each podcast episode was left, for the Android and Windows apps, kept by the iPhone's own podcast library with its rule for
/// when an episode counts as finished (`PodcastCompletion`). An episode is named by its audio address.
extension LaydioEngine {
    struct PlaceAnswer: Encodable, Sendable { var url: String, ms: Int, secondsLeft: Int?, played: Bool }

    struct Unfinished: Encodable, Sendable { var url: String, title: String, show: String, feed: String, artwork: String?, secondsLeft: Int? }
    struct PodcastHomeAnswer: Encodable, Sendable { var following: [ShowCard], unfinished: [Unfinished] }

    private static let podcastPlaces = PodcastLibrary(defaults: .app)

    func podcastPlaceCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        let library = Self.podcastPlaces
        switch method {
        case "podcast.place":
            // `id` is the audio address; where to start playing it.
            let url = try need(a.id)
            let ref = try episodeRef(url, a)
            return PlaceAnswer(url: url, ms: Int(library.startPosition(ref) * 1000), secondsLeft: nil, played: library.progress(of: ref)?.played ?? false)
        case "podcast.progress":
            // `ms` is where it is now, `to` the episode's length in seconds (0 when unknown).
            let url = try need(a.id)
            let ref = try episodeRef(url, a)
            let position = Double(a.ms ?? 0) / 1000
            let duration: TimeInterval? = (a.to ?? 0) > 0 ? Double(a.to ?? 0) : nil
            if PodcastCompletion.isComplete(position: position, duration: duration) { library.markPlayed(ref, true) }
            else { library.setPosition(ref, position: position, duration: duration) }
            return PlaceAnswer(url: url, ms: Int(position * 1000), secondsLeft: nil, played: library.isPlayed(ref.itemID))
        case "podcast.places":
            // `query` is audio addresses, one per line; only the ones begun or finished are answered.
            return (a.query ?? "").split(separator: "\n").compactMap { line -> PlaceAnswer? in
                let url = String(line)
                guard let p = library.progress(LocalMedia.itemID(url)), p.played || p.position > 10 else { return nil }
                let left = PodcastCompletion.remaining(position: p.position, duration: p.duration).map(Int.init)
                return PlaceAnswer(url: url, ms: Int(p.position * 1000), secondsLeft: left, played: p.played)
            }
        case "podcast.home":
            return podcastHome()
        case "podcast.follow":
            // `id` is the show's feed; `flag` follows it, otherwise it is unfollowed.
            guard let feed = a.id.flatMap(URL.init(string:)) else { throw MusicError.notFound }
            let service = PodcastService(defaults: .app)
            if a.flag == true { _ = try await service.subscribe(feed) } else { service.unsubscribe(feed) }
            return podcastHome()
        default: throw MusicError.unsupported(method)
        }
    }

    private func podcastHome() -> PodcastHomeAnswer {
        PodcastHomeAnswer(
            following: PodcastService(defaults: .app).subscriptions().map { ShowCard(id: $0.feedURL.absoluteString, title: $0.title, author: $0.author, artwork: $0.artwork?.absoluteString) },
            unfinished: Self.podcastPlaces.continueListening().map { ref, progress in
                Unfinished(url: ref.audioURL.absoluteString, title: ref.title, show: ref.showTitle, feed: ref.feedURL.absoluteString, artwork: ref.artwork?.absoluteString,
                           secondsLeft: PodcastCompletion.remaining(position: progress.position, duration: progress.duration).map(Int.init))
            })
    }

    /// `name` is the episode's title, `query` the show's, `mode` the show's feed address.
    private func episodeRef(_ url: String, _ a: Arguments) throws -> PodcastEpisodeRef {
        guard let audio = URL(string: url) else { throw MusicError.notFound }
        var ref = PodcastEpisodeRef(audio: audio, title: a.name ?? "", showTitle: a.query ?? "", feed: a.mode.flatMap(URL.init(string:)) ?? audio)
        ref.artwork = a.image.flatMap(URL.init(string:))
        return ref
    }
}

extension PodcastEpisodeRef {
    init(audio: URL, title: String, showTitle: String, feed: URL) {
        self.itemID = LocalMedia.itemID(audio.absoluteString)
        self.title = title
        self.audioURL = audio
        self.showTitle = showTitle
        self.feedURL = feed
    }
}
