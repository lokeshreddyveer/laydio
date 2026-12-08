import Foundation

enum MusicLibraryTab: String, CaseIterable, Identifiable, Sendable, Codable {
    case overview, artists, albums, songs, playlists, podcasts, history, local
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: Localized.string("All")
        case .songs: Localized.string("Songs")
        case .albums: Localized.string("Albums")
        case .artists: Localized.string("Artists")
        case .playlists: Localized.string("Playlists")
        case .podcasts: Localized.string("Podcasts")
        case .history: Localized.string("History")
        case .local: Localized.string("Local files")
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .songs: "heart"
        case .albums: "square.stack"
        case .artists: "person.2"
        case .playlists: "music.note.list"
        case .podcasts: "mic"
        case .history: "clock"
        case .local: "internaldrive"
        }
    }

    /// Where the scroll position of this tab is remembered.
    var scrollKey: String { "library:" + rawValue }

    /// Songs are rows by nature; the other tabs hold cards.
    var holdsSongs: Bool {
        switch self { case .songs, .podcasts, .history, .local: true; case .overview, .albums, .artists, .playlists: false }
    }

    var sorts: [MusicLibrarySort] {
        switch self {
        case .overview: []
        case .songs: [.recentlyAdded, .recentlyPlayed, .mostPlayed, .title, .artist, .album, .duration]
        case .podcasts: [.recentlyAdded, .recentlyPlayed, .title, .duration]
        case .albums: [.recentlyAdded, .recentlyPlayed, .title, .artist, .releaseDate, .mostPlayed, .trackCount]
        case .artists: [.recentlyAdded, .title, .recentlyPlayed, .mostPlayed, .savedSongs, .savedAlbums]
        case .playlists: [.userOrder, .recentlyAdded, .title]
        case .history: [.recentlyPlayed, .mostPlayed]
        case .local: [.userOrder, .recentlyPlayed, .mostPlayed, .title, .artist, .album, .duration]
        }
    }

    var defaultSort: MusicLibrarySort { sorts.first ?? .recentlyAdded }

    var modes: [MusicLibraryViewMode] {
        switch self {
        case .songs, .podcasts, .local: [.list, .compact, .table, .grid]
        case .history: [.list, .compact]
        case .overview: []
        case .albums, .artists, .playlists: [.grid, .list, .compact]
        }
    }

    /// Only tabs whose content is found by the quick filter offer a source filter.
    var offersSourceFilter: Bool { self == .songs || self == .albums || self == .artists }
}
