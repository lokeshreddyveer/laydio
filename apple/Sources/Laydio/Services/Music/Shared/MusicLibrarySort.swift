import Foundation

enum MusicLibrarySort: String, CaseIterable, Identifiable, Sendable, Codable {
    case recentlyAdded, recentlyPlayed, title, artist, album, releaseDate, duration, userOrder
    /// Added later: the play count over the whole history. Older saved values still decode, since no raw value changed.
    case mostPlayed
    /// For Artists and Albums: how many saved songs, how many saved albums, how many songs an album has.
    case savedSongs, savedAlbums, trackCount
    var id: String { rawValue }

    var title: String {
        switch self {
        case .recentlyAdded: Localized.string("Recently added")
        case .recentlyPlayed: Localized.string("Recently played")
        case .title: Localized.string("A to Z")
        case .artist: Localized.string("Artist")
        case .album: Localized.string("Album")
        case .releaseDate: Localized.string("Release date")
        case .duration: Localized.string("Duration")
        case .userOrder: Localized.string("My order")
        case .mostPlayed: Localized.string("Most played")
        case .savedSongs: Localized.string("Saved songs")
        case .savedAlbums: Localized.string("Saved albums")
        case .trackCount: Localized.string("Track count")
        }
    }

    /// What a reversed order means in words, for the menu.
    var reversedTitle: String {
        switch self {
        case .recentlyAdded: Localized.string("Oldest first")
        case .recentlyPlayed: Localized.string("Least recently played first")
        case .title, .artist, .album: Localized.string("Z to A")
        case .releaseDate: Localized.string("Oldest release first")
        case .duration: Localized.string("Longest first")
        case .userOrder: Localized.string("Reverse my order")
        case .mostPlayed: Localized.string("Least played first")
        case .savedSongs, .savedAlbums, .trackCount: Localized.string("Fewest first")
        }
    }
}
