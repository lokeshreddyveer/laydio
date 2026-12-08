import Foundation

enum MusicStatsRules {
    /// Rows kept one by one. Older rows are folded into rollups, never dropped.
    static let playCap = 50_000
    /// How many rows are folded at once when the cap is passed, so folding does not happen on every play.
    static let foldBatch = 5_000
    static let longVideoLimit: TimeInterval = 15 * 60
    static let maxTickStep: TimeInterval = 2
    static let writeEverySeconds = 30
    static let topSongs = 10, topArtists = 8, topAlbums = 6
    static let onRepeatDays = 30, onRepeatLimit = 20, onRepeatSeedMinimum = 5

    /// Sources that serve video; a long item from one of them is a mix, a stream or a podcast, not a song.
    static let videoProviders: Set<String> = ["youtube-music", "youtube", "piped", "invidious"]
    static let localProviderID = "local"

    /// Position at which a play counts: half the track, at most 30 s; 30 s when the length is unknown.
    static func playThreshold(duration: TimeInterval) -> TimeInterval { duration > 1 ? min(duration / 2, 30) : 30 }

    /// Audio and local files are songs at any length. Videos count only up to 15 minutes (unknown length gets the benefit of the doubt).
    /// When the item carries its own video flag that decides; the provider list is the fallback for items saved before the flag existed.
    static func isSong(_ t: MusicTrack) -> Bool {
        if let v = t.isVideo { if !v { return true } } else if !videoProviders.contains(t.providerID) { return true }
        return t.durationMs <= 0 || t.duration <= longVideoLimit
    }

    static func isLocal(_ t: MusicTrack) -> Bool { t.providerID == localProviderID }

    /// The lead name of a credit line: cut at the first ";" and at the earliest featuring marker. Nil for empty and "Unknown artist".
    static func leadName(_ line: String) -> String? {
        var s = line
        if let r = s.range(of: ";") { s = String(s[..<r.lowerBound]) }
        var cut = s.endIndex
        for m in [" feat.", " feat ", " ft.", " ft ", " featuring "] {
            if let r = s.range(of: m, options: .caseInsensitive), r.lowerBound < cut { cut = r.lowerBound }
        }
        let name = s[..<cut].trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name.caseInsensitiveCompare("Unknown artist") == .orderedSame { return nil }
        return name
    }

    struct Credit: Hashable, Sendable { var id: String?; var name: String; var thumbnails: [MusicThumbnail] }

    /// Who a song is credited to. A collaboration counts toward each linked artist; with no linked artists the lead name of the plain line is used.
    static func credits(for t: MusicTrack) -> [Credit] {
        if isLocal(t) {
            let line = t.artists.map(\.name).joined(separator: "; ")
            guard let n = LocalArtistName.primary(line) else { return [] }
            return [Credit(id: "LOCALARTIST:" + n, name: n, thumbnails: t.thumbnails)]
        }
        let linked = t.artists.filter { !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        if !linked.isEmpty { return linked.map { Credit(id: $0.id, name: $0.name, thumbnails: $0.thumbnails) } }
        guard let n = leadName(t.artistLine) else { return [] }
        return [Credit(id: nil, name: n, thumbnails: [])]
    }
}
