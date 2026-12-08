import Foundation

/// What the engine needs to know about one row of any tab, taken once and kept: folded text for searching and sorting, plus numbers.
struct MusicLibraryEntry: Sendable, Equatable {
    var title = ""
    var subtitle = ""
    var album = ""
    var provider = ""
    var durationMs: Int64 = 0
    /// 1 for a podcast episode.
    var isPodcast = false
    /// Seconds since 1970 of the last play, 0 when never played.
    var playedAt: Double = 0
    /// How many times it was played over the whole history; 0 when never played.
    var plays = 0
    /// Seconds since 1970 the item was created (a playlist); 0 when unknown.
    var created: Double = 0
    var year = 0
    /// Everything the quick filter searches, folded.
    var haystack = ""
    var sortTitle = ""
    var sortSubtitle = ""
    var sortAlbum = ""
    /// Saved songs credited to an artist (or on an album), saved albums by an artist, and the songs an album has: from what the library holds, 0 when unknown.
    var songs = 0
    var albums = 0
    var trackCount = 0
}
