import Foundation

/// Merges what several sources answered into one list: the same song from two sources is shown once (the copy that already has a stream
/// wins), and the best match for the words typed comes first.
enum MusicSearchRanker {
    static func normalise(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func words(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// Same recording: the same ISRC, or the same title and first artist with lengths within three seconds (an unknown length does not block a match).
    static func isSame(_ a: MusicTrack, _ b: MusicTrack) -> Bool {
        if let x = a.isrc?.uppercased(), let y = b.isrc?.uppercased(), !x.isEmpty, x == y { return true }
        guard normalise(a.title) == normalise(b.title), !normalise(a.title).isEmpty else { return false }
        guard normalise(a.artists.first?.name ?? "") == normalise(b.artists.first?.name ?? "") else { return false }
        if a.durationMs > 0, b.durationMs > 0 { return abs(a.durationMs - b.durationMs) <= 3_000 }
        return true
    }

    private static func hasStream(_ t: MusicTrack) -> Bool { !(t.directStreams ?? []).isEmpty }

    /// 3 exact, 2 one contains the other, 1 every word of the query appears, 0 otherwise.
    static func matchTier(query: String, title: String, artist: String) -> Int {
        let q = normalise(query), t = normalise(title), a = normalise(artist)
        guard !q.isEmpty, !t.isEmpty else { return 0 }
        if q == t || q == t + a || q == a + t { return 3 }
        if t.contains(q) || q.contains(t) { return 2 }
        let hay = t + a
        let ws = words(query)
        return !ws.isEmpty && ws.allSatisfy { hay.contains(normalise($0)) } ? 1 : 0
    }

    static func score(_ t: MusicTrack, query: String, context: MusicSearchRankContext? = nil) -> Int {
        let fit = Int((max(0, MusicSearchScoring.score(track: t, query: query)) * 1_000).rounded())
        let pop = min(50, Int(log10(Double(max(0, t.popularity ?? 0)) + 1) * 10))
        // With an intent, the core words (the person or title searched) are scored too and the better fit counts: "Devi Sri Prasad Telugu songs" fits his songs.
        var best = fit
        if let c = context, c.intent.isNatural, !c.intent.core.isEmpty, c.intent.core != query {
            best = max(fit, Int((max(0, MusicSearchScoring.score(track: t, query: c.intent.core)) * 1_000).rounded()))
        }
        return best + (hasStream(t) ? 60 : 0) + pop + (context?.bonus(t) ?? 0)
    }

    /// Merges the sources' songs: one copy of each recording (same ISRC, or same title, artist, length, version, stated language and film: a remaster, live,
    /// remix, instrumental, karaoke, cover, another language or another soundtrack stays its own result), then the best fit first.
    static func mergeTracks(_ lists: [[MusicTrack]], query: String, context: MusicSearchRankContext? = nil) -> [MusicTrack] {
        var kept: [MusicTrack] = []
        for t in MusicSearchMerge.interleave(lists, key: { $0.uid }) {
            if let i = kept.firstIndex(where: { MusicTrackVersion.sameRecording($0, t) }) {
                let old = kept[i]
                if (!hasStream(old) && hasStream(t)) || (hasStream(old) == hasStream(t) && (t.popularity ?? 0) > (old.popularity ?? 0)) { kept[i] = t }
            } else { kept.append(t) }
        }
        // Each song is scored once, then sorted on the numbers (scoring inside the comparison repeated the work at every step of the sort).
        return kept.enumerated().map { (offset: $0.offset, element: $0.element, score: score($0.element, query: query, context: context)) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }
            .map(\.element)
    }

    /// Orders any named item (artist, album, playlist) by how well its name fits the words typed; equal fits keep their order.
    static func rank<T>(_ items: [T], query: String, name: (T) -> String) -> [T] {
        items.enumerated().sorted { a, b in
            let x = matchTier(query: query, title: name(a.element), artist: ""), y = matchTier(query: query, title: name(b.element), artist: "")
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
    }
}
