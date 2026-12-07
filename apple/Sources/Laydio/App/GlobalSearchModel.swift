import Foundation

// Adapted from Laydio `Services/GlobalSearchService.swift`: Laydio's global search has two groups, Music and Podcasts.

/// What a result is. The order here is the order of the groups on the results page.
enum SearchResultKind: String, CaseIterable, Sendable, Hashable {
    case podcast, music

    var groupTitle: String {
        switch self {
        case .music: "Music"
        case .podcast: "Podcasts"
        }
    }
    var typeLabel: String {
        switch self {
        case .music: "Music"
        case .podcast: "Podcast"
        }
    }
    var symbol: String {
        switch self {
        case .music: "music.note"
        case .podcast: "mic"
        }
    }
}

/// Where choosing a result goes.
enum SearchDestination: Hashable, Sendable {
    /// A track, album or artist from Music.
    case music(MusicSearchTarget)
    /// A podcast show from the public directory; choosing it opens the show in Podcasts.
    case podcast(feedURL: URL, title: String, author: String, artwork: URL?)
}

struct SearchResult: Identifiable, Hashable, Sendable {
    /// Stable identity ("<kind>:<item id>").
    let id: String
    let kind: SearchResultKind
    let title: String
    let subtitle: String
    let sourceID: UUID?
    let sourceName: String?
    let artworkURL: String?
    let destination: SearchDestination
    /// Higher is more relevant. See `GlobalSearchService.score`.
    let score: Double
    var rating: Double? = nil
}

/// The result groups, filled per kind.
struct GlobalSearchResults: Sendable {
    var query = ""
    /// Per kind, best first, at most the requested limit.
    var byKind: [SearchResultKind: [SearchResult]] = [:]
    /// Whether more results exist beyond what was returned for that kind.
    var hasMore: Set<SearchResultKind> = []

    var isEmpty: Bool { byKind.values.allSatisfy(\.isEmpty) }

    /// The same results with only the ones that pass `test`.
    func keeping(_ test: (SearchResult) -> Bool) -> GlobalSearchResults {
        var copy = self
        for (kind, list) in byKind { copy.byKind[kind] = list.filter(test) }
        return copy
    }
}

extension GlobalSearchService {
    /// Per-kind page size.
    static let pageSize = 24

    /// One search across Laydio: Music and Podcasts, asked at the same time.
    static func search(_ query: String, kinds: Set<SearchResultKind> = Set(SearchResultKind.allCases), limit: Int = pageSize) async -> GlobalSearchResults {
        async let music = withMusic(GlobalSearchResults(query: query), query: query, kinds: kinds, limit: limit)
        async let pods = podcastRows(query: query, kinds: kinds, limit: limit)
        var out = await music
        let p = await pods
        if !p.isEmpty { out.byKind[.podcast] = p }
        return out
    }

    private static func podcastRows(query: String, kinds: Set<SearchResultKind>, limit: Int) async -> [SearchResult] {
        guard kinds.contains(.podcast), PodcastGlobalSearch.isInstalled else { return [] }
        return await PodcastGlobalSearch.rows(for: query, limit: min(limit, PodcastGlobalSearch.limit))
    }

    /// Adds Music's rows (tracks, albums, artists) when Music is connected and the music group is asked for.
    static func withMusic(_ results: GlobalSearchResults, query: String, kinds: Set<SearchResultKind>, limit: Int) async -> GlobalSearchResults {
        guard kinds.contains(.music), MusicGlobalSearch.isInstalled else { return results }
        let rows = await MusicGlobalSearch.rows(for: query, limit: min(limit, MusicGlobalSearch.limit))
        guard !rows.isEmpty else { return results }
        var out = results
        out.byKind[.music] = rows
        return out
    }
}
