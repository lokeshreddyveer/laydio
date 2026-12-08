import Foundation

// Plain Explore values, shared with the Android and Windows engine.

/// What a shelf holds. Each kind is drawn with the app's own component for it (song rows, album and artist cards, chart and category cards).
enum DiscoveryContentType: String, CaseIterable, Sendable {
    case songs, albums, artists, playlists, charts, countries, languages, genres, moods, activities, eras, cultures, collections
}

enum ExploreGlobalSection: String, CaseIterable, Sendable {
    case overview, songs, albums, artists, playlists

    var type: ExploreChartType? {
        switch self { case .overview: nil; case .songs: .songs; case .albums: .albums; case .artists: .artists; case .playlists: .playlists }
    }
    var title: String {
        switch self {
        case .overview: Localized.string("Overview")
        case .songs: Localized.string("Songs")
        case .albums: Localized.string("Albums")
        case .artists: Localized.string("Artists")
        case .playlists: Localized.string("Playlists")
        }
    }
}
