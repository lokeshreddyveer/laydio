import Foundation

struct MusicLyricSubLine: Codable, Hashable, Sendable {
    var text: String
    /// The same for the line's background vocal, when it has one.
    var background: String? = nil
}
