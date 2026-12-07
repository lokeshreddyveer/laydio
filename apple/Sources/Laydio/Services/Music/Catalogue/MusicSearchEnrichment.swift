import Foundation

/// Search integration: the ONE hook the search runner calls for every source's answer.
enum MusicSearchEnrichment {
    typealias Plain = @Sendable (any MusicMetadataProvider, String, MusicSearchKind, MusicPagination?) async throws -> MusicSearchChunk

    /// A source that can only describe songs: it has a catalogue role and no audio.
    static func isCatalogueOnly(_ caps: MusicCapabilities) -> Bool { caps.contains(.catalogue) && !caps.contains(.audio) }

    /// Wraps one source's search. Catalogue-only sources show songs only once a playable copy is verified; playable sources also get the
    /// catalogue's spelling of the query asked in the background and merged in. Any failure of the catalogue leaves the plain answer.
    static func run(provider: any MusicMetadataProvider, query: String, kind: MusicSearchKind, page: MusicPagination?, plain: Plain) async throws -> MusicSearchChunk {
        let runtime = MusicCatalogRuntime.shared
        guard runtime.isEnabled, let matcher = runtime.matcher, kind == .all || kind == .songs else { return try await plain(provider, query, kind, page) }
        await runtime.refreshCountry()
        if isCatalogueOnly(provider.capabilities) {
            var chunk = try await plain(provider, query, kind, page)
            chunk.hints = chunk.results.compactMap { r -> MusicAlbum? in if case .album(let a) = r { a } else { nil } }
            chunk.results = await onlyPlayable(chunk.results, matcher: matcher)
            return chunk
        }
        guard provider.capabilities.contains(.audio) || provider.capabilities.contains(.search) else { return try await plain(provider, query, kind, page) }
        async let expansion = matcher.expand(query)
        var chunk = try await plain(provider, query, kind, page)
        let exp = await expansion
        guard page == nil || kind == .all, exp.canonical != nil else { return chunk }
        var seen = Set(chunk.results.compactMap { r -> String? in if case .track(let t) = r { t.uid } else { nil } })
        for q in exp.queries.prefix(2) {
            guard let more = try? await MusicStreamResolver.withDeadline(4, { try await provider.searchTracks(q, page: nil).items }) else { continue }
            for t in more where seen.insert(t.uid).inserted { chunk.results.append(.track(t)) }
        }
        return chunk
    }

    /// A catalogue source's answer for search: its own albums, artists and playlists never show; each song shows only as its verified playable twin
    /// (the twin is a track of a playable source), in the catalogue's order, without repeats.
    static func onlyPlayable(_ results: [MusicSearchResult], matcher: MusicCatalogMatcher) async -> [MusicSearchResult] {
        let tracks = results.compactMap { r -> MusicTrack? in if case .track(let t) = r { t } else { nil } }
        guard !tracks.isEmpty else { return [] }
        let twins = await matcher.playable(tracks)
        var out: [MusicSearchResult] = []
        var seen = Set<String>()
        for w in twins { if let w, seen.insert(w.uid).inserted { out.append(.track(w)) } }
        return out
    }

    /// Playlist and chart tracks from a catalogue list: only the verified-playable ones, no placeholder rows and no count of what was left out.
    static func playableOnly(_ tracks: [MusicTrack]) async -> [MusicTrack] {
        let rt = MusicCatalogRuntime.shared
        guard rt.isEnabled, let m = rt.matcher else { return tracks }
        return await m.playable(tracks, budget: 10).compactMap { $0 }
    }
}

/// Who made a film's music, read from the film's Wikipedia page (its infobox "music" line). No key, no account. The names become a hint, never a result: the Top
/// result reads them to tell a film's real album from an upload or an older film of the same name. A failure or a slow answer is simply no hint.
enum MusicFilmComposerHint {
    private static let cache = HintCache()
    private actor HintCache {
        var values: [String: [String]] = [:]
        func get(_ k: String) -> [String]? { values[k] }
        func set(_ k: String, _ v: [String]) { if values.count > 200 { values.removeAll() }; values[k] = v }
    }

    /// Hint albums (title = the searched words, artists = the composers) for a short title-like query, or none.
    static func hints(core: String, language: String?, http: MusicHTTP = MusicHTTP()) async -> [MusicAlbum] {
        let words = core.split(separator: " ").count
        guard (1...6).contains(words), core.count >= 3 else { return [] }
        let key = MusicText.normalize(core) + "|" + (language ?? "")
        let names: [String]
        if let known = await cache.get(key) { names = known }
        else {
            names = (try? await MusicStreamResolver.withDeadline(4, { try await composers(core: core, language: language, http: http) })) ?? []
            await cache.set(key, names)
        }
        guard !names.isEmpty else { return [] }
        return [MusicAlbum(id: "wikipedia:" + key, providerID: "wikipedia", title: core, artists: names.map { MusicArtistRef(id: "wikipedia:" + $0, name: $0) })]
    }

    private static func composers(core: String, language: String?, http: MusicHTTP) async throws -> [String] {
        guard let api = URL(string: "https://en.wikipedia.org/w/api.php") else { return [] }
        let asked = [core, language, "film"].compactMap { $0 }.joined(separator: " ")
        let found = try await http.getObject(api, query: ["action": "query", "list": "search", "srsearch": asked, "srlimit": "3", "format": "json"])
        let rows = ((found as? [String: Any])?["query"] as? [String: Any])?["search"] as? [[String: Any]] ?? []
        let want = Set(MusicSearchScoring.tokens(core))
        // The first hit whose title holds every searched word and says it is a film.
        guard let title = rows.compactMap({ $0["title"] as? String }).first(where: {
            let t = $0.lowercased()
            return want.isSubset(of: Set(MusicSearchScoring.tokens($0))) && (t.contains("film") || t == core.lowercased())
        }) else { return [] }
        let page = try await http.getObject(api, query: ["action": "query", "titles": title, "prop": "revisions", "rvprop": "content", "rvslots": "main", "format": "json", "formatversion": "2"])
        let pages = ((page as? [String: Any])?["query"] as? [String: Any])?["pages"] as? [[String: Any]] ?? []
        let text = (((pages.first?["revisions"] as? [[String: Any]])?.first?["slots"] as? [String: Any])?["main"] as? [String: Any])?["content"] as? String ?? ""
        return parse(infobox: text, field: "music") + parse(infobox: text, field: "director")
    }

    /// The names on the infobox's `| music = …` entry.
    nonisolated static func parse(infobox text: String, field: String = "music") -> [String] {
        guard let r = text.range(of: "\\n\\s*\\|\\s*\(field)\\s*=\\s*", options: .regularExpression) else { return [] }
        var line = String(text[r.upperBound...])
        if let end = line.range(of: #"\n\s*\|\s*\w[\w ]*="#, options: .regularExpression) { line = String(line[..<end.lowerBound]) }
        line = line.replacingOccurrences(of: #"<ref[^>]*>.*?</ref>|<ref[^>]*/>|<!--.*?-->"#, with: "", options: [.regularExpression])
        line = line.replacingOccurrences(of: #"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]"#, with: "$1", options: .regularExpression)
        line = line.replacingOccurrences(of: #"\{\{\s*[A-Za-z ]*\|"#, with: "|", options: .regularExpression)
        line = line.replacingOccurrences(of: #"\}\}|<br\s*/?>|\*|\(.*?\)"#, with: "|", options: .regularExpression)
        let parts = line.replacingOccurrences(of: ",", with: "|").replacingOccurrences(of: " & ", with: "|").replacingOccurrences(of: "\n", with: "|").split(separator: "|")
        var seen = Set<String>(), out: [String] = []
        for p in parts {
            let n = p.trimmingCharacters(in: .whitespacesAndNewlines)
            if n.count >= 3, n.count <= 40, seen.insert(n.lowercased()).inserted { out.append(n) }
        }
        return Array(out.prefix(6))
    }
}
