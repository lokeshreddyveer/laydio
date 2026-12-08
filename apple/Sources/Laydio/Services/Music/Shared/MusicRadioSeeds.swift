import Foundation

/// What the Radio page offers a start from: the playing song, liked songs and recently played songs, each once.
enum MusicRadioSeeds {
    static let perGroup = 6

    static func unique(_ tracks: [MusicTrack], excluding: Set<String> = [], limit: Int = perGroup) -> [MusicTrack] {
        var seen = excluding, out: [MusicTrack] = []
        for t in tracks where seen.insert(t.uid).inserted {
            out.append(t)
            if out.count == limit { break }
        }
        return out
    }
}
