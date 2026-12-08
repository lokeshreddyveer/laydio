import Foundation

/// The releases a language's page offers under "New releases": every source's albums in one list, each once, newest first, and the window that shows them.
enum MusicFreshPool {
    private static func key(_ a: MusicAlbum) -> String {
        let title = MusicText.normalize(MusicCandidateRules.cleanTitle(a.title))
        return title + "|" + MusicText.normalize(a.artists.first?.name ?? "")
    }

    /// Lists merged by title and first artist: the copy with the more exact date is kept, and the result is newest first.
    static func merge(_ lists: [[MusicAlbum]]) -> [MusicAlbum] {
        var byKey: [String: MusicAlbum] = [:]
        var order: [String] = []
        for a in lists.joined() where !a.title.isEmpty {
            let k = key(a)
            if let have = byKey[k] {
                let better = (MusicReleaseDate.parse(a.releaseDate)?.precision ?? .year) > (MusicReleaseDate.parse(have.releaseDate)?.precision ?? .year) && MusicReleaseDate.parse(a.releaseDate) != nil
                if better { byKey[k] = a }
            } else { byKey[k] = a; order.append(k) }
        }
        return order.compactMap { byKey[$0] }.sorted { x, y in
            let a = MusicReleaseDate.sortKey(x.releaseDate), b = MusicReleaseDate.sortKey(y.releaseDate)
            if a.0 != b.0 { return a.0 > b.0 }
            if a.1 != b.1 { return a.1 > b.1 }
            return x.title.localizedCaseInsensitiveCompare(y.title) == .orderedAscending          // a fixed order for ties, so two loads read the same
        }
    }

    static func releases(_ pool: [MusicAlbum], in w: MusicNewWindow, now: Date = Date()) -> [MusicAlbum] {
        pool.filter { MusicReleaseDate.isWithin($0.releaseDate, w, now: now) }
    }

    /// The narrowest window that holds at least `minimum` releases (a week with two releases is not worth opening on), else the widest one.
    static func defaultWindow(_ pool: [MusicAlbum], now: Date = Date(), minimum: Int = 3) -> MusicNewWindow {
        MusicNewWindow.allCases.first { releases(pool, in: $0, now: now).count >= minimum } ?? .year
    }
}
