import Foundation

/// A byte range as the client asked for it. `end` is inclusive; nil means "to the end".
struct MusicByteRange: Equatable, Sendable {
    var start: Int64
    var end: Int64?
    /// Set for "bytes=-N": the last N bytes of the file. `start` is 0 and `end` nil in that case.
    var suffix: Int64? = nil
}
