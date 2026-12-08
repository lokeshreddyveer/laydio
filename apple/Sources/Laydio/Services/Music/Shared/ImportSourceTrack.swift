import Foundation

struct ImportSourceTrack: Codable, Hashable, Sendable, Identifiable {
    /// The Spotify track id when known.
    var spotifyID: String?
    var title: String
    var artists: [String]
    var album: String?
    var durationMs: Int64?
    var explicit: Bool?

    /// Cache key: the Spotify id, or for a track with none (local file, CSV row) a synthetic `~title|first artist`.
    var key: String { spotifyID ?? "~" + ImportMatcher.norm(title) + "|" + ImportMatcher.norm(artists.first ?? "") }
    var id: String { key }
}
