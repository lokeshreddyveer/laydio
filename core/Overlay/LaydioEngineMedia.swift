import Foundation

/// Live radio and podcasts for the Android and Windows apps, over the same directory clients and feed reader the iPhone app uses.
extension LaydioEngine {
    struct EpisodeAnswer: Encodable, Sendable {
        var id: String, title: String, summary: String, audio: String
        var artwork: String?
        var published: Int64?
        var seconds: Int?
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
                                                published: $0.published.map { Int64($0.timeIntervalSince1970 * 1000) }, seconds: $0.duration.map(Int.init))
                              })
        case "explore.chart":
            // A source's own ranked list for a place: Apple's charts unless another source is named. The same fetchers the iPhone's Explore uses.
            let region = (a.name ?? "us").lowercased()
            let type = ExploreChartType(rawValue: a.mode ?? "songs") ?? .songs
            let plan = ExploreSourcePlan(providerID: a.id ?? ITunesChartsDiscoveryProvider.id, region: region, languageMode: .none, type: type, window: nil,
                                         genre: nil, genreNotApplied: false, limit: 50, scope: .region(region))
            return try await ExploreLiveFetcher().rows(for: plan).map(item)
        default: throw MusicError.unsupported(method)
        }
    }

    private func card(_ s: PodcastSubscription) -> ShowCard {
        ShowCard(id: s.feedURL.absoluteString, title: s.title, author: s.author, artwork: s.artwork?.absoluteString)
    }
}
