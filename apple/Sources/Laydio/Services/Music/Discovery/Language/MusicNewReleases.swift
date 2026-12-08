import Foundation


/// One shared copy of ListenBrainz's fresh releases per number of days, kept for a quarter of an hour, with callers that ask while it is being fetched joining the same fetch.
actor ListenBrainzFeedCache {
    static let shared = ListenBrainzFeedCache()
    static let lifetime: TimeInterval = 15 * 60
    private var kept: [Int: (at: Date, rows: [MusicFreshReleases.Release])] = [:]
    private var running: [Int: Task<[MusicFreshReleases.Release], Error>] = [:]

    func releases(days: Int, now: Date = Date(), fetch: @escaping @Sendable () async throws -> [MusicFreshReleases.Release]) async throws -> [MusicFreshReleases.Release] {
        if let k = kept[days], now.timeIntervalSince(k.at) < Self.lifetime { return k.rows }
        if let t = running[days] { return try await t.value }
        let t = Task { try await fetch() }
        running[days] = t
        defer { running[days] = nil }
        let rows = try await t.value
        if !rows.isEmpty { kept[days] = (now, rows) }
        return rows
    }

    private var keptCharts: [String: (at: Date, rows: [MusicFreshReleases.Release])] = [:]
    private var runningCharts: [String: Task<[MusicFreshReleases.Release], Error>] = [:]

    /// The same, for one country's chart.
    func chart(country: String, now: Date = Date(), fetch: @escaping @Sendable () async throws -> [MusicFreshReleases.Release]) async throws -> [MusicFreshReleases.Release] {
        if let k = keptCharts[country], now.timeIntervalSince(k.at) < Self.lifetime { return k.rows }
        if let t = runningCharts[country] { return try await t.value }
        let t = Task { try await fetch() }
        runningCharts[country] = t
        defer { runningCharts[country] = nil }
        let rows = try await t.value
        if !rows.isEmpty { keptCharts[country] = (now, rows) }
        return rows
    }

    private var keptRows: [String: (at: Date, rows: [MusicFreshReleases.SpotifySongRow])] = [:]
    private var runningRows: [String: Task<[MusicFreshReleases.SpotifySongRow], Error>] = [:]

    /// The same for lists of Spotify songs (a playlist's rows, or one song's date), under a key of their own.
    func rows(key: String, now: Date = Date(), fetch: @escaping @Sendable () async throws -> [MusicFreshReleases.SpotifySongRow]) async throws -> [MusicFreshReleases.SpotifySongRow] {
        if let k = keptRows[key], now.timeIntervalSince(k.at) < Self.lifetime { return k.rows }
        if let t = runningRows[key] { return try await t.value }
        let t = Task { try await fetch() }
        runningRows[key] = t
        defer { runningRows[key] = nil }
        let rows = try await t.value
        if !rows.isEmpty {
            keptRows[key] = (now, rows)
            if keptRows.count > 1_500, let oldest = keptRows.min(by: { $0.value.at < $1.value.at })?.key { keptRows[oldest] = nil }
        }
        return rows
    }

    func forget() { kept = [:]; keptCharts = [:]; keptRows = [:] }
}

/// The sources that date their releases. Each answers on its own; one failing never costs the others.
struct MusicFreshReleases: Sendable {
    var http: MusicHTTP = MusicHTTP()

    /// A dated release a source names. `cover` is the source's own picture of it, used when the music source has none; `source` names where it came from (for the scoreboard and for conflicts).
    struct Release: Sendable, Equatable { var title: String; var artist: String; var date: String; var cover: String? = nil; var source: String = "" }

    /// JioSaavn's newest albums in one language: dated to the day, and already that language's.
    func jioSaavn(_ l: MusicLanguage) async throws -> [MusicAlbum] {
        guard let code = l.jioSaavnCode else { return [] }
        let launch = try await JioSaavnProvider(http: http).launchData(languages: [code])
        return JioSaavnDiscoveryProvider.newAlbums(in: launch, languages: [l])
    }

    /// ListenBrainz's fresh releases of the last `days` days (every language together, the newest first). Its answer grows fast (a week is 0.6 MB, a month 5 MB, three months 16 MB and 13 s), so a page asks for three weeks and never more than a month.
    func listenBrainz(days: Int = 21) async throws -> [Release] {
        let n = max(1, min(days, 30))
        // Every language page, Recently Added and Listen Now ask for the same list (it holds every language); it is fetched once and shared while it is fresh, and a fetch already running is joined.
        return try await ListenBrainzFeedCache.shared.releases(days: n) {
            let data = try await self.http.get(URL(string: "https://api.listenbrainz.org/1/explore/fresh-releases/")!, query: ["days": String(n), "sort": "release_date", "past": "true", "future": "false"])          // the explore page does not list these two, but the server honours them
            // Whatever the server sends, a release dated after tomorrow is not new yet.
            let latest = Date().addingTimeInterval(86_400)
            return Self.parseListenBrainz(data).filter { MusicReleaseDate.parse($0.date).map { $0.start <= latest } ?? false }
        }
    }

    /// Apple's most-played albums in one country, each with the day it came out: what is new and played there. A feed for the languages written in Latin letters, where no source dates releases by language.
    func appleCharts(country: String) async throws -> [Release] {
        let cc = country.lowercased()
        guard cc.count == 2, cc.allSatisfy(\.isLetter) else { return [] }
        return try await ListenBrainzFeedCache.shared.chart(country: cc) {
            let data = try await self.http.get(URL(string: "https://rss.marketingtools.apple.com/api/v2/\(cc)/music/most-played/50/albums.json")!)
            return Self.parseAppleCharts(data)
        }
    }

    /// Apple's store search for a language's recent albums: dated to the day, each with the store's own genre ("Telugu", "Tamil", "Bollywood", "K-Pop"), which is what shows an album is in the language.
    /// Three searches (new songs, new album, the year), each kept 15 minutes and shared.
    func itunes(language l: MusicLanguage, now: Date = Date()) async throws -> [Release] {
        guard l.script != .latin, let country = l.countries.first(where: { MusicLanguageCatalog.languages(ofCountry: $0).first == l }) ?? l.countries.first else { return [] }
        let year = MusicReleaseDate.calendar.component(.year, from: now)
        var all: [Release] = []
        for term in ["\(l.englishName) new songs", "\(l.englishName) new album", "\(l.englishName) \(year)"] {
            let rows = try? await ListenBrainzFeedCache.shared.chart(country: "itunes|\(l.rawValue)|\(term)") {
                var c = URLComponents(string: "https://itunes.apple.com/search")!
                c.queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "country", value: country), URLQueryItem(name: "media", value: "music"), URLQueryItem(name: "entity", value: "album"), URLQueryItem(name: "limit", value: "200")]
                return Self.parseITunes(try await self.http.get(c.url!), language: l)
            }
            all += rows ?? []
        }
        return all
    }

    /// The newest songs of the language on Spotify's own list, each dated to the day by its own page, joined into the albums (the films) they come from: "Radhe Radhe (From "Aakasamlo Oka Tara")" is
    /// the album "Aakasamlo Oka Tara"; a song with no film is its own single. The album's day is its earliest song's. Dates are asked 6 at a time and kept.
    func spotifyLatest(language l: MusicLanguage, songs: Int = 40) async throws -> [Release] {
        let ids = MusicSpotifyEditorial.playlistIDs(for: l)
        guard !ids.isEmpty else { return [] }
        let client = SpotifyEmbedClient(http: http)
        var list: [SpotifySongRow] = []
        for id in ids {
            // Only a list Spotify itself publishes counts: the page's owner line must read "Spotify" (a list a person made, or one that changed hands, is left out), whatever the table or file said.
            let rows = try? await ListenBrainzFeedCache.shared.rows(key: "spotify|list|\(id)") { () -> [SpotifySongRow] in
                let e = try await client.entity(SpotifyLink(kind: .playlist, id: id))
                guard MusicSpotifyEditorial.isEditorial(owner: e.subtitle) else { return [] }
                return e.rows.prefix(songs).map { SpotifySongRow(id: $0.id, title: $0.title, artist: $0.artists.first ?? "") }
            }
            list += rows ?? []
        }
        guard !list.isEmpty else { return [] }
        var dated: [(row: SpotifySongRow, date: String)] = []          // each row carries the cover its own page gave
        var index = 0
        while index < list.count {
            let batch = Array(list[index..<min(index + 6, list.count)])
            let got = await withTaskGroup(of: (Int, String?).self) { g -> [(Int, String?)] in
                for (i, r) in batch.enumerated() {
                    g.addTask {
                        let rows = try? await ListenBrainzFeedCache.shared.rows(key: "spotify|date|\(r.id)") { () -> [SpotifySongRow] in
                            let e = try await client.entity(SpotifyLink(kind: .track, id: r.id))
                            return [SpotifySongRow(id: r.id, title: e.releaseDate ?? "", artist: "", cover: e.covers.max { $0.width < $1.width }?.url)]
                        }
                        return (i, rows?.first.flatMap { $0.title.isEmpty ? nil : ($0.title + "|" + ($0.cover ?? "")) })
                    }
                }
                var out: [(Int, String?)] = []
                for await x in g { out.append(x) }
                return out
            }
            for (i, d) in got {
                guard let d else { continue }
                var row = batch[i]
                let bits = d.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                if bits.count == 2, !bits[1].isEmpty { row.cover = bits[1] }
                dated.append((row, bits[0]))
            }
            index += 6
            if Task.isCancelled { break }
        }
        return Self.joinIntoAlbums(dated)
    }

    struct SpotifySongRow: Sendable, Equatable { var id: String; var title: String; var artist: String; var cover: String? = nil }

    /// The film a song's title names. Spotify writes it as `(From "X")` and also as `- From "X"` (a dash, no brackets), which the film parser does not read, so that form is read here first.
    static func filmName(inTitle t: String) -> String? {
        if let r = t.range(of: #"[-–—]\s*[Ff]rom\s+(?:the\s+(?:movie|film)\s+)?["“”']([^"“”']{2,80})["“”']"#, options: .regularExpression) {
            let inner = String(t[r])
            if let q = inner.firstIndex(where: { "\"“”'".contains($0) }), let e = inner.lastIndex(where: { "\"“”'".contains($0) }), q < e {
                let name = String(inner[inner.index(after: q)..<e]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { return name }
            }
        }
        return MusicFilmResolver.fromFilm(inSongTitle: t)
    }

    /// For one album built from several dated songs: a more exact date beats a less exact one, and of two equally exact dates the earlier is the album's.
    static func isBetterAlbumDate(_ new: String, than old: String) -> Bool {
        guard let n = MusicReleaseDate.parse(new) else { return false }
        guard let o = MusicReleaseDate.parse(old) else { return true }
        return n.precision != o.precision ? n.precision > o.precision : n.start < o.start
    }

    /// Songs dated one by one, joined into albums by the film named in the title (else each song alone), newest first.
    static func joinIntoAlbums(_ songs: [(row: SpotifySongRow, date: String)]) -> [Release] {
        var byAlbum: [String: Release] = [:], order: [String] = []
        for (row, date) in songs {
            let film = Self.filmName(inTitle: row.title)
            let title = (film ?? MusicCandidateRules.cleanTitle(row.title)).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty, MusicReleaseDate.parse(date) != nil else { continue }
            let key = MusicText.normalize(title)
            if let have = byAlbum[key] { if Self.isBetterAlbumDate(date, than: have.date) { byAlbum[key]?.date = date }; if have.cover == nil { byAlbum[key]?.cover = row.cover } }
            else { byAlbum[key] = Release(title: title, artist: row.artist, date: date, cover: row.cover, source: "spotify latest"); order.append(key) }
        }
        return order.compactMap { byAlbum[$0] }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.title < $1.title }
    }

    /// The store's genres that name a language where the language's own name is not the genre (Bollywood is Hindi's, K-Pop Korean's, J-Pop Japanese's).
    static func itunesGenre(_ genre: String, is l: MusicLanguage) -> Bool {
        let g = genre.lowercased().trimmingCharacters(in: .whitespaces)
        if g.isEmpty { return false }
        if g == l.englishName.lowercased() { return true }
        return l.lastFMTags.contains { $0.lowercased() == g && g.count >= 5 && g != "indian" }
    }

    static func parseITunes(_ data: Data, language l: MusicLanguage) -> [Release] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let rows = root["results"] as? [[String: Any]] else { return [] }
        return rows.compactMap { r in
            guard let t = (r["collectionName"] as? String)?.trimmingCharacters(in: .whitespaces), !t.isEmpty, t.count <= 200,
                  let a = (r["artistName"] as? String)?.trimmingCharacters(in: .whitespaces), !a.isEmpty, a.count <= 200,
                  let d = r["releaseDate"] as? String, MusicReleaseDate.parse(d) != nil,
                  let genre = r["primaryGenreName"] as? String, itunesGenre(genre, is: l) else { return nil }
            return Release(title: t, artist: a, date: String(d.prefix(10)), cover: Self.bigCover(r["artworkUrl100"] as? String), source: "itunes")
        }
    }

    /// The countries whose own main language is this one (France for French, Brazil for Portuguese), by the country table, in a fixed order, at most `limit`. Every one is asked: a country the chart feed
    /// does not serve answers nothing and is skipped, and the rows of the others are mixed so no country is favoured by its name or its place in the list.
    static func chartCountries(for l: MusicLanguage, limit: Int = 6) -> [String] {
        Array(l.countries.filter { MusicLanguageCatalog.languages(ofCountry: $0).first == l }.sorted().prefix(limit))
    }

    /// Apple's artwork address with the size asked for 600 points (the feed gives 100); only an Apple picture address is changed, anything else is kept as it is.
    static func bigCover(_ url: String?) -> String? {
        guard let url, url.hasPrefix("https://"), !url.isEmpty, url.count <= 600 else { return nil }
        return url.replacingOccurrences(of: "/100x100bb", with: "/600x600bb").replacingOccurrences(of: "100x100bb.", with: "600x600bb.")
    }

    static func parseAppleCharts(_ data: Data) -> [Release] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = (root["feed"] as? [String: Any])?["results"] as? [[String: Any]] else { return [] }
        return rows.compactMap { r in
            guard let t = (r["name"] as? String)?.trimmingCharacters(in: .whitespaces), !t.isEmpty, t.count <= 200,
                  let a = (r["artistName"] as? String)?.trimmingCharacters(in: .whitespaces), !a.isEmpty, a.count <= 200,
                  let d = r["releaseDate"] as? String, MusicReleaseDate.parse(d) != nil else { return nil }
            return Release(title: t, artist: a, date: String(d.prefix(10)), cover: Self.bigCover(r["artworkUrl100"] as? String), source: "apple charts")
        }
    }

    static func parseListenBrainz(_ data: Data) -> [Release] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = (root["payload"] as? [String: Any])?["releases"] as? [[String: Any]] else { return [] }
        return rows.compactMap { r in
            guard let t = (r["release_name"] as? String)?.trimmingCharacters(in: .whitespaces), !t.isEmpty, t.count <= 200,
                  let a = (r["artist_credit_name"] as? String)?.trimmingCharacters(in: .whitespaces), !a.isEmpty, a.count <= 200,
                  let d = r["release_date"] as? String, MusicReleaseDate.parse(d) != nil else { return nil }
            return Release(title: t, artist: a, date: String(d.prefix(10)), source: "listenbrainz")
        }
    }
}
