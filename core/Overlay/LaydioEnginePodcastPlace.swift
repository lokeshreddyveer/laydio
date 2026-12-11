import Foundation

/// Where each podcast episode was left, for the Android and Windows apps, kept by the iPhone's own podcast library with its rule for
/// when an episode counts as finished (`PodcastCompletion`). An episode is named by its audio address.
extension LaydioEngine {
    struct PlaceAnswer: Encodable, Sendable { var url: String, ms: Int, secondsLeft: Int?, played: Bool }

    struct Unfinished: Encodable, Sendable { var url: String, title: String, show: String, feed: String, artwork: String?, secondsLeft: Int? }
    struct PodcastHomeAnswer: Encodable, Sendable { var following: [ShowCard], unfinished: [Unfinished] }

    struct QueuedEpisode: Encodable, Sendable { var url: String, title: String, show: String, feed: String, artwork: String?, summary: String, chapters: String? }
    struct NextEpisodeAnswer: Encodable, Sendable { var next: QueuedEpisode? }
    struct ChapterAnswer: Encodable, Sendable { var ms: Int, title: String }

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
        case "podcast.mark":
            // `flag` marks it played, otherwise unplayed.
            library.markPlayed(try episodeRef(try need(a.id), a), a.flag ?? true)
            return [QueuedEpisode]()
        case "podcast.queue":
            // Up Next. `to` says what to do: 0 lists,
            // 1 adds last, 2 plays next, 3 removes, 4 empties it.
            switch a.to ?? 0 {
            case 1: library.addToQueue(try episodeRef(try need(a.id), a))
            case 2: library.playNext(try episodeRef(try need(a.id), a))
            case 3: library.removeFromQueue(LocalMedia.itemID(try need(a.id)))
            case 4: library.clearQueue()
            default: break
            }
            return library.queue.map(queued)
        case "podcast.next":
            // The episode that ended is played; then Up Next, else the show's next unplayed episode, as on iPhone.
            let ref = try episodeRef(try need(a.id), a)
            library.markPlayed(ref, true)
            if let n = library.popQueue() { return NextEpisodeAnswer(next: queued(n)) }
            guard library.continuesShow, let address = a.mode.flatMap(URL.init(string:)),
                  let feed = try? await PodcastService(defaults: .app).load(address),
                  let e = PodcastShowOrder.neighbour(of: ref, in: feed, forward: true, isPlayed: { library.progress(of: $0)?.played ?? false })
            else { return NextEpisodeAnswer(next: nil) }
            let show = PodcastSubscription(feedURL: address, title: ref.showTitle, author: "", artwork: feed.artwork)
            return NextEpisodeAnswer(next: queued(PodcastEpisodeRef(e, show: show, showArtwork: feed.artwork)))
        case "podcast.chapters":
            guard let address = a.id.flatMap(URL.init(string:)) else { throw MusicError.notFound }
            return PodcastExtras.parseChapters(try await PodcastService(defaults: .app).data(address)).map { ChapterAnswer(ms: Int($0.start * 1000), title: $0.title) }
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

    private func queued(_ r: PodcastEpisodeRef) -> QueuedEpisode {
        QueuedEpisode(url: r.audioURL.absoluteString, title: r.title, show: r.showTitle, feed: r.feedURL.absoluteString, artwork: r.artwork?.absoluteString,
                      summary: r.summary, chapters: r.chaptersURL?.absoluteString)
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
        ref.chaptersURL = a.chapters.flatMap(URL.init(string:))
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
