import Foundation

enum MusicLibraryEngine {
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }

    static func entry(title: String, subtitle: String, album: String = "", provider: String, durationMs: Int64 = 0, isPodcast: Bool = false,
                      playedAt: Double = 0, created: Double = 0, year: Int = 0, plays: Int = 0) -> MusicLibraryEntry {
        let t = fold(title), s = fold(subtitle), a = fold(album)
        return MusicLibraryEntry(title: title, subtitle: subtitle, album: album, provider: provider, durationMs: durationMs, isPodcast: isPodcast,
                                 playedAt: playedAt, plays: plays, created: created, year: year, haystack: t + " " + s + " " + a, sortTitle: t, sortSubtitle: s, sortAlbum: a)
    }

    static func trackEntry(_ t: MusicTrack, playedAt: Double = 0, plays: Int = 0) -> MusicLibraryEntry {
        entry(title: t.title, subtitle: t.artistLine, album: t.album?.title ?? "", provider: t.providerID, durationMs: t.durationMs,
              isPodcast: t.isPodcast == true, playedAt: playedAt, plays: plays)
    }

    static func albumEntry(_ a: MusicAlbum, stat: MusicLibraryStat? = nil) -> MusicLibraryEntry {
        var e = entry(title: a.title, subtitle: a.artists.map(\.name).joined(separator: ", "), provider: a.providerID, playedAt: stat?.lastPlayed ?? 0, year: year(of: a.releaseDate), plays: stat?.plays ?? 0)
        e.songs = stat?.songs ?? 0; e.trackCount = a.totalTracks ?? 0
        return e
    }

    static func artistEntry(_ a: MusicArtist, stat: MusicLibraryStat? = nil) -> MusicLibraryEntry {
        var e = entry(title: a.name, subtitle: a.genres.joined(separator: ", "), provider: a.providerID, playedAt: stat?.lastPlayed ?? 0, plays: stat?.plays ?? 0)
        e.songs = stat?.songs ?? 0; e.albums = stat?.albums ?? 0
        return e
    }

    static func playlistEntry(_ p: LocalPlaylist) -> MusicLibraryEntry {
        entry(title: p.name, subtitle: "", provider: "local", created: p.created.timeIntervalSince1970)
    }

    /// The year at the start of a release date such as "2019-05-03" or "2019"; 0 when there is none.
    static func year(of date: String?) -> Int {
        guard let date, date.count >= 4, let y = Int(date.prefix(4)), (1000...3000).contains(y) else { return 0 }
        return y
    }

    /// The last time each track was played, by `uid`. History arrives newest first, so the first sighting wins.
    static func lastPlayed(_ history: [PlayRecord]) -> [String: Double] {
        var out: [String: Double] = [:]
        out.reserveCapacity(min(history.count, 20_000))
        for r in history where out[r.track.uid] == nil { out[r.track.uid] = r.at.timeIntervalSince1970 }
        return out
    }

    /// How many times each track was played over the whole history, by `uid`.
    static func playCounts(_ history: [PlayRecord]) -> [String: Int] {
        var out: [String: Int] = [:]
        out.reserveCapacity(min(history.count, 20_000))
        for r in history { out[r.track.uid, default: 0] += 1 }
        return out
    }

    private static func cmp(_ a: String, _ b: String) -> Int {
        switch a.compare(b, options: [.numeric]) { case .orderedAscending: -1; case .orderedSame: 0; case .orderedDescending: 1 }
    }

    /// The indices of `entries` in the natural order of `sort`: newest first for the time sorts, A to Z for the text sorts, shortest first for
    /// duration, the source order for `userOrder`. Ties keep the source order, so the result is the same every time.
    static func order(_ entries: [MusicLibraryEntry], sort: MusicLibrarySort) -> [Int] {
        let n = entries.count
        var idx = Array(0..<n)
        func by(_ less: @escaping (MusicLibraryEntry, MusicLibraryEntry) -> Int) {
            idx.sort { a, b in
                let c = less(entries[a], entries[b])
                return c != 0 ? c < 0 : a < b
            }
        }
        switch sort {
        case .recentlyAdded, .userOrder: break
        case .mostPlayed: by { $0.plays != $1.plays ? ($0.plays > $1.plays ? -1 : 1) : ($0.playedAt == $1.playedAt ? 0 : ($0.playedAt > $1.playedAt ? -1 : 1)) }
        case .recentlyPlayed: by { $0.playedAt == $1.playedAt ? 0 : ($0.playedAt > $1.playedAt ? -1 : 1) }
        case .title: by { cmp($0.sortTitle, $1.sortTitle) }
        case .artist: by { let c = cmp($0.sortSubtitle, $1.sortSubtitle); return c != 0 ? c : cmp($0.sortTitle, $1.sortTitle) }
        case .album: by { let c = cmp($0.sortAlbum, $1.sortAlbum); return c != 0 ? c : cmp($0.sortTitle, $1.sortTitle) }
        case .savedSongs: by { $0.songs != $1.songs ? ($0.songs > $1.songs ? -1 : 1) : cmp($0.sortTitle, $1.sortTitle) }
        case .savedAlbums: by { $0.albums != $1.albums ? ($0.albums > $1.albums ? -1 : 1) : cmp($0.sortTitle, $1.sortTitle) }
        case .trackCount: by { $0.trackCount != $1.trackCount ? ($0.trackCount > $1.trackCount ? -1 : 1) : cmp($0.sortTitle, $1.sortTitle) }
        case .releaseDate: by { $0.year == $1.year ? 0 : ($0.year > $1.year ? -1 : 1) }
        case .duration: by { $0.durationMs == $1.durationMs ? 0 : ($0.durationMs < $1.durationMs ? -1 : 1) }
        }
        return idx
    }

    /// Keeps the indices of `order` whose entry passes the filter, in the same order, then reverses when asked.
    static func select(order: [Int], entries: [MusicLibraryEntry], filter: MusicLibraryFilterState, reversed: Bool) -> [Int] {
        let terms = filter.terms
        var out: [Int]
        if terms.isEmpty && filter.source == nil { out = order }
        else {
            out = order.filter { i in
                let e = entries[i]
                if let s = filter.source, e.provider != s { return false }
                for t in terms where !e.haystack.contains(t) { return false }
                return true
            }
        }
        return reversed ? out.reversed() : out
    }

    /// Distinct providers with how many entries each, most first. Feeds the source filter menu.
    static func providers(_ entries: [MusicLibraryEntry]) -> [(id: String, count: Int)] {
        var counts: [String: Int] = [:]
        for e in entries { counts[e.provider, default: 0] += 1 }
        return counts.map { (id: $0.key, count: $0.value) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.id < $1.id }
    }
}
