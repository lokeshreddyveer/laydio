import Foundation

/// Live radio and podcasts for the Android and Windows apps, over the same directory clients and feed reader the iPhone app uses.
extension LaydioEngine {
    struct EpisodeAnswer: Encodable, Sendable {
        var id: String, title: String, summary: String, audio: String
        var artwork: String?
        var published: Int64?
        var seconds: Int?
        var chapters: String?
    }
    struct ShowAnswer: Encodable, Sendable {
        var title: String, author: String, summary: String
        var artwork: String?
        var episodes: [EpisodeAnswer]
    }
    struct ShowCard: Encodable, Sendable { var id: String, title: String, author: String, artwork: String? }

    func mediaCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        switch method {
        case "radio.list":
            let query: LiveRadioQuery = switch a.mode ?? "popular" {
            case "language": .language(a.name ?? "")
            case "country": .country(a.name ?? "")
            case "tag": .tag(a.name ?? "")
            case "search": .search(a.name ?? "")
            default: .popular
            }
            return try await LiveRadioDirectory.shared.stations(query)
        case "podcast.top":
            let genre = a.to.flatMap(PodcastGenre.init(rawValue:))
            let found = try await PodcastCatalogService().top(genre: genre, limit: 30)
            return found.shows.map(card)
        case "podcast.search":
            return try await PodcastService(defaults: .app).search(a.query ?? "").map(card)
        case "podcast.show":
            guard let url = a.id.flatMap(URL.init(string:)) else { throw MusicError.unsupported("a missing feed address") }
            let feed = try await PodcastService(defaults: .app).load(url)
            return ShowAnswer(title: feed.title, author: feed.author, summary: feed.summary, artwork: feed.artwork?.absoluteString,
                              episodes: feed.episodes.prefix(100).map {
                                  EpisodeAnswer(id: $0.id, title: $0.title, summary: $0.displaySummary, audio: $0.audioURL.absoluteString,
                                                artwork: ($0.artwork ?? feed.artwork)?.absoluteString,
                                                published: $0.published.map { Int64($0.timeIntervalSince1970 * 1000) }, seconds: $0.duration.map(Int.init), chapters: $0.chaptersURL?.absoluteString)
                              })
        case "explore.chart":
            // A source's own ranked list for a place: Apple's charts unless another source is named. The same fetchers the iPhone's Explore uses.
            let region = (a.name ?? "us").lowercased()
            let type = ExploreChartType(rawValue: a.mode ?? "songs") ?? .songs
            let plan = ExploreSourcePlan(providerID: a.id ?? ITunesChartsDiscoveryProvider.id, region: region, languageMode: .none, type: type, window: nil,
                                         genre: nil, genreNotApplied: false, limit: 50, scope: .region(region))
            return try await ExploreLiveFetcher().rows(for: plan).map(item)
        case "explore.collections":
            // The directory of featured collections, with the category each belongs to (editorial, genres, languages, moods, activities, eras...).
            return try await collectionDirectory().map {
                CollectionCard(id: $0.id.raw, title: $0.title, summary: $0.summary, category: $0.category.rawValue, artwork: $0.artworkURL, source: $0.providerName)
            }
        case "explore.collection":
            let all = try await collectionDirectory()
            guard let one = all.first(where: { $0.id.raw == a.id }) else { throw MusicError.notFound }
            let loader = ExploreLiveCollectionLoader(fetcher: ExploreLiveFetcher())
            return try await loader.items(of: one).map(item)
        default: throw MusicError.unsupported(method)
        }
    }

    struct CollectionCard: Encodable, Sendable { var id: String, title: String, summary: String?, category: String, artwork: String?, source: String }

    /// The directory asks every source and can take a minute; as on iPhone, the quick sources' first page is handed over at once and the
    /// full directory replaces it in the keep when the slow sources have answered.
    private func collectionDirectory() async throws -> [ExploreCollection] {
        if let kept = Self.collectionsKept, Date().timeIntervalSince(kept.at) < 15 * 60 { return kept.list }
        let box = CollectionsBox()
        Task.detached {
            do {
                let all = try await ExploreLiveCollectionLoader(fetcher: ExploreLiveFetcher()).directory(early: { await box.setFirst($0) })
                await box.setFull(all)
                await MainActor.run { Self.collectionsKept = (Date(), all) }
            } catch { await box.fail() }
        }
        while true {
            if let first = await box.answer() { 
                if !first.isEmpty, await box.isDone() == false { await MainActor.run { Self.collectionsKept = (Date().addingTimeInterval(-14 * 60), first) } }
                return first
            }
            if await box.failed { throw MusicError.network("no source answered") }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
    }
    actor CollectionsBox {
        private var first: [ExploreCollection]?, full: [ExploreCollection]?
        private(set) var failed = false
        func setFirst(_ l: [ExploreCollection]) { if first == nil, !l.isEmpty { first = l } }
        func setFull(_ l: [ExploreCollection]) { full = l }
        func fail() { failed = true }
        func answer() -> [ExploreCollection]? { full ?? first }
        func isDone() -> Bool { full != nil }
    }
    private static var collectionsKept: (at: Date, list: [ExploreCollection])?

    private func card(_ s: PodcastSubscription) -> ShowCard {
        ShowCard(id: s.feedURL.absoluteString, title: s.title, author: s.author, artwork: s.artwork?.absoluteString)
    }
}
