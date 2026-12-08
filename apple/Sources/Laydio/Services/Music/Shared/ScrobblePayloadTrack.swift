import Foundation

/// The cleaned values plus the few extra facts each service payload uses.
struct ScrobblePayloadTrack: Sendable, Equatable {
    var artist: String
    var title: String
    var album: String
    var durationMs: Int64
    var isrc: String?
    var originURL: String?
}
