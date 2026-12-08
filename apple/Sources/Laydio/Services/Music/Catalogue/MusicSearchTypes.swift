import Foundation

// Plain search values, shared with the Android and Windows engine.

/// The type chips above the results.
enum MusicSearchKind: String, CaseIterable, Identifiable, Sendable {
    case all, songs, artists, albums, films, playlists, podcasts
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: Localized.string("All"); case .songs: Localized.string("Songs"); case .artists: Localized.string("Artists")
        case .albums: Localized.string("Albums"); case .playlists: Localized.string("Playlists")
        case .films: Localized.string("Films"); case .podcasts: Localized.string("Podcasts")
        }
    }
    /// Films and podcasts are shown from what the All search already found (the film graph and the podcast directory), so those two tabs never search the music sources again.
    var fetchKind: MusicSearchKind { self == .films || self == .podcasts ? .all : self }
    /// What the All chip asks for; the other chips ask for one type and can page.
    var types: Set<MusicSearchType> {
        switch self {
        case .all: [.track, .artist, .album, .playlist]
        case .songs: [.track]; case .artists: [.artist]; case .albums: [.album]; case .playlists: [.playlist]
        case .films, .podcasts: [.track, .artist, .album, .playlist]
        }
    }
    var pages: Bool { fetchKind != .all }
}

struct MusicSearchChunk: Sendable {
    var providerID: String; var results: [MusicSearchResult]; var next: MusicPagination?
    /// Albums a catalogue-only source (iTunes) described. They are never shown or played; the Top result reads them to tell a film's real album from a lookalike upload.
    var hints: [MusicAlbum] = []
}
