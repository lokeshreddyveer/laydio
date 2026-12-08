import Foundation

struct ImportList: Codable, Hashable, Sendable, Identifiable {
    var kind: ImportListKind
    var name: String
    var owner: String?
    var coverURL: String?
    /// Only for link reads: what "Update from Spotify" reads again.
    var shareURL: String?
    var tracks: [ImportSourceTrack]
    /// Non-songs and blank titles that were left out.
    var skipped = 0
    /// The page showed only the first 100 and the rest could not be read.
    var truncated = false
    var id: String { name + "|" + kind.rawValue + "|" + (shareURL ?? "") }
}
