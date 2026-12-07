import Foundation

// Live internet radio from the free, community-run Radio Browser directory (https://www.radio-browser.info, no key, no account). Laydio sends only the
// filter asked for (a language, a country code, a tag, the words typed) and a plain User-Agent; never anything about the person.
//
// Metadata rules (kept apart and never guessed):
// - language: what the station declared (`languagecodes`, else its `language` names mapped to ISO codes). A station in India is not "Hindi" because it is
//   in India; a Telugu station in the United States is still Telugu.
// - country / region: where the station is, as listed.
// - tags: format and genre as the station's tags say ("news", "classical"). A tag is never read as a language.
// Unknown stays unknown: an empty list, a nil.

/// One live station.
struct LiveStation: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var stream: URL
    var homepage: URL?
    var favicon: URL?
    /// Format and genre tags, lower case, as listed.
    var tags: [String] = []
    /// ISO 3166-1 alpha-2, upper case.
    var countryCode: String?
    var country: String?
    /// State or province, as listed.
    var region: String?
    /// Declared language names, lower case, as listed ("telugu").
    var languages: [String] = []
    /// Declared ISO 639 base codes ("te"); derived from the names only when the station gave names and no codes.
    var languageCodes: [String] = []
    var codec: String?
    var bitrate: Int?
    var isHLS = false
    /// The directory's last check of the stream; nil when unknown.
    var lastCheckOK: Bool?
    var clicks = 0
    var votes = 0

    var hasKnownLanguage: Bool { !languageCodes.isEmpty }
}

/// A language, country or tag with how many stations carry it.
struct LiveFacet: Identifiable, Hashable, Sendable {
    var id: String { key }
    /// What the directory is asked with: a language's lower-case English name, a country code, a tag.
    var key: String
    var title: String
    var count: Int
    /// For languages: the ISO base code when known.
    var code: String?
}

/// Pure parsing and ranking, tested without the network.
enum LiveRadioRules {
    /// English language name (lower case) → ISO 639-1/2 base code, from the system's own list.
    static let languageCodes: [String: String] = {
        let en = Locale(identifier: "en")
        var map: [String: String] = [:]
        for c in Locale.LanguageCode.isoLanguageCodes.map(\.identifier) where c.count <= 3 {
            if let n = en.localizedString(forLanguageCode: c)?.lowercased(), map[n] == nil || c.count == 2 { map[n] = c }
        }
        return map
    }()

    static func split(_ s: Any?) -> [String] {
        guard let s = s as? String else { return [] }
        var out: [String] = []
        for part in s.split(whereSeparator: { $0 == "," || $0 == ";" }) {
            let t = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !t.isEmpty, !out.contains(t) { out.append(t) }
        }
        return out
    }

    static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let s = v as? String { return Int(s) }
        return nil
    }

    static func url(_ v: Any?) -> URL? {
        guard let s = (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty, let u = URL(string: s), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return u
    }

    /// One station from the directory's JSON, or nil when it has no playable address or no name.
    static func station(_ d: [String: Any]) -> LiveStation? {
        guard let id = d["stationuuid"] as? String, !id.isEmpty,
              let stream = url(d["url_resolved"]) ?? url(d["url"]) else { return nil }
        let name = (d["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return nil }
        let names = split(d["language"])
        var codes = split(d["languagecodes"]).compactMap { PodcastFeed.baseLanguage($0) }
        if codes.isEmpty { codes = names.compactMap { languageCodes[$0] } }
        var seen = Set<String>(); codes = codes.filter { seen.insert($0).inserted }
        let cc = (d["countrycode"] as? String)?.trimmingCharacters(in: .whitespaces).uppercased()
        let state = (d["state"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let country = (d["country"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let codec = (d["codec"] as? String)?.trimmingCharacters(in: .whitespaces)
        let bitrate = int(d["bitrate"])
        return LiveStation(id: id, name: name, stream: stream, homepage: url(d["homepage"]), favicon: url(d["favicon"]), tags: split(d["tags"]),
                           countryCode: cc?.count == 2 ? cc : nil, country: country?.isEmpty == false ? country : nil, region: state?.isEmpty == false ? state : nil,
                           languages: names, languageCodes: codes, codec: codec?.isEmpty == false && codec?.uppercased() != "UNKNOWN" ? codec : nil,
                           bitrate: bitrate.flatMap { $0 > 0 ? $0 : nil }, isHLS: int(d["hls"]) == 1, lastCheckOK: int(d["lastcheckok"]).map { $0 == 1 },
                           clicks: int(d["clickcount"]) ?? 0, votes: int(d["votes"]) ?? 0)
    }

    /// A list of stations, the same stream listed twice kept once (the directory has many duplicates).
    static func stations(_ data: Data) -> [LiveStation] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        var seenID = Set<String>(), seenStream = Set<String>(), seenName = Set<String>()
        var out: [LiveStation] = []
        for d in arr {
            guard let s = station(d) else { continue }
            let nameKey = s.name.lowercased() + "|" + (s.countryCode ?? "")
            guard seenID.insert(s.id).inserted, seenStream.insert(s.stream.absoluteString).inserted, seenName.insert(nameKey).inserted else { continue }
            out.append(s)
        }
        return out
    }

    static func facets(_ data: Data, kind: LiveFacetKind) -> [LiveFacet] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return arr.compactMap { d in
            let count = int(d["stationcount"]) ?? 0
            guard count > 0 else { return nil }
            switch kind {
            case .language:
                guard let n = (d["name"] as? String)?.lowercased(), !n.isEmpty else { return nil }
                let code = (d["iso_639"] as? String).flatMap { PodcastFeed.baseLanguage($0) } ?? languageCodes[n]
                let title = code.flatMap { Locale.current.localizedString(forLanguageCode: $0) } ?? n.capitalized
                return LiveFacet(key: n, title: title.capitalized(with: .current), count: count, code: code)
            case .country:
                guard let cc = ((d["iso_3166_1"] as? String) ?? (d["countrycode"] as? String))?.uppercased(), cc.count == 2 else { return nil }
                let title = Locale.current.localizedString(forRegionCode: cc) ?? (d["name"] as? String) ?? cc
                return LiveFacet(key: cc, title: title, count: count)
            case .tag:
                guard let n = (d["name"] as? String)?.lowercased().trimmingCharacters(in: .whitespaces), n.count >= 2, n.count <= 24 else { return nil }
                return LiveFacet(key: n, title: n.capitalized(with: .current), count: count)
            }
        }
    }

    // MARK: ranking

    /// What the person's listening says, for the recommendation order.
    struct Taste: Sendable {
        /// Broadcast languages, most wanted first.
        var languages: [String] = []
        /// Tag → weight from plays and favourites.
        var tags: [String: Double] = [:]
        var favourites: Set<String> = []
        var plays: [String: Int] = [:]
        var regionCode: String?
        /// Stations that failed in this app recently.
        var failing: Set<String> = []
    }

    /// Priority order: broadcast language > format/genre > favourite or frequent > region > reliability > popularity (discovery). A station with no declared
    /// language gets no language credit (never assumed from its country).
    static let languageTier = 1000.0

    static func score(_ s: LiveStation, taste: Taste) -> Double {
        var v = 0.0
        // Each language step outweighs every later factor together (at most ~800), so a more wanted language always comes first.
        if let rank = taste.languages.firstIndex(where: { s.languageCodes.contains($0) }) { v += languageTier * Double(max(1, 10 - rank)) }
        let tagWeight = s.tags.reduce(0.0) { $0 + (taste.tags[$1] ?? 0) }
        v += min(300, tagWeight * 60)
        if taste.favourites.contains(s.id) { v += 160 }
        v += min(140, Double(taste.plays[s.id] ?? 0) * 20)
        if let r = taste.regionCode, s.countryCode == r { v += 90 }
        if s.lastCheckOK == true { v += 40 } else if s.lastCheckOK == false { v -= 400 }
        if taste.failing.contains(s.id) { v -= 600 }
        if let b = s.bitrate, b >= 64 { v += 10 }
        v += min(60, log10(Double(s.clicks) + 1) * 18)
        return v
    }

    static func ranked(_ list: [LiveStation], taste: Taste) -> [LiveStation] {
        let scored: [(station: LiveStation, score: Double)] = list.map { ($0, score($0, taste: taste)) }
        let sorted = scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.station.clicks > b.station.clicks
        }
        return sorted.map(\.station)
    }

    /// Keeps only stations that declared one of these languages (a language shelf never shows a station whose language is unknown or different).
    static func declaring(_ code: String, _ list: [LiveStation]) -> [LiveStation] { list.filter { $0.languageCodes.contains(code) } }

    /// "Telugu · India · AAC 128k": the known facts only.
    static func facts(_ s: LiveStation, locale: Locale = .current) -> String {
        var parts: [String] = []
        if let c = s.languageCodes.first { parts.append(locale.localizedString(forLanguageCode: c)?.capitalized(with: locale) ?? c.uppercased()) }
        if let cc = s.countryCode { parts.append(locale.localizedString(forRegionCode: cc) ?? s.country ?? cc) } else if let c = s.country { parts.append(c) }
        if let codec = s.codec { parts.append(s.bitrate.map { "\(codec.uppercased()) \($0)k" } ?? codec.uppercased()) }
        return parts.joined(separator: " · ")
    }
}

enum LiveFacetKind: String, Sendable { case language, country, tag }

/// What a station list is asked for.
enum LiveRadioQuery: Hashable, Sendable {
    case popular
    case language(String)        // the lower-case English name the directory uses
    case country(String)         // ISO code
    case tag(String)
    case search(String)
    case byIDs([String])

    var path: (String, [URLQueryItem]) {
        let common = [URLQueryItem(name: "hidebroken", value: "true"), URLQueryItem(name: "order", value: "clickcount"), URLQueryItem(name: "reverse", value: "true")]
        switch self {
        case .popular: return ("/json/stations/search", common + [URLQueryItem(name: "limit", value: "60")])
        case .language(let n): return ("/json/stations/search", common + [URLQueryItem(name: "language", value: n), URLQueryItem(name: "languageExact", value: "true"), URLQueryItem(name: "limit", value: "80")])
        case .country(let c): return ("/json/stations/search", common + [URLQueryItem(name: "countrycode", value: c), URLQueryItem(name: "limit", value: "80")])
        case .tag(let t): return ("/json/stations/search", common + [URLQueryItem(name: "tag", value: t), URLQueryItem(name: "tagExact", value: "true"), URLQueryItem(name: "limit", value: "80")])
        case .search(let w): return ("/json/stations/search", common + [URLQueryItem(name: "name", value: w), URLQueryItem(name: "limit", value: "60")])
        case .byIDs(let ids): return ("/json/stations/byuuid", [URLQueryItem(name: "uuids", value: ids.prefix(60).joined(separator: ","))])
        }
    }
}

enum LiveRadioError: Error, LocalizedError {
    case unreachable
    var errorDescription: String? { Localized.string("The radio directory could not be reached.") }
}

/// The directory client: several mirrors tried in turn, identical requests shared, answers kept 10 minutes in memory (at most 60), parsing off the main thread.
actor LiveRadioDirectory {
    static let shared = LiveRadioDirectory()
    static let mirrors = ["de1.api.radio-browser.info", "de2.api.radio-browser.info", "fi1.api.radio-browser.info", "nl1.api.radio-browser.info", "at1.api.radio-browser.info"]
    static let lifetime: TimeInterval = 600
    static let cacheLimit = 60

    private let fetch: @Sendable (URL) async throws -> Data
    private let now: @Sendable () -> Date
    private var cache: [String: (at: Date, data: Data)] = [:]
    private var inFlight: [String: Task<Data, Error>] = [:]
    /// The mirror that answered last; tried first next time.
    private var preferred = 0
    private(set) var requests = 0

    init(now: @escaping @Sendable () -> Date = { Date() }, fetch: @escaping @Sendable (URL) async throws -> Data = LiveRadioDirectory.networkFetch) {
        self.now = now; self.fetch = fetch
    }

    static let networkFetch: @Sendable (URL) async throws -> Data = { url in
        var r = URLRequest(url: url, timeoutInterval: 12)
        r.setValue("Laydio/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await HTTPClient.app.fetch(r, maxBytes: 6_000_000)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw LiveRadioError.unreachable }
        return data
    }

    func stations(_ q: LiveRadioQuery) async throws -> [LiveStation] {
        let (path, items) = q.path
        let data = try await get(path, items)
        return LiveRadioRules.stations(data)
    }

    func facets(_ kind: LiveFacetKind) async throws -> [LiveFacet] {
        let items = [URLQueryItem(name: "order", value: "stationcount"), URLQueryItem(name: "reverse", value: "true"), URLQueryItem(name: "hidebroken", value: "true"),
                     URLQueryItem(name: "limit", value: kind == .tag ? "120" : "200")]
        let path = switch kind { case .language: "/json/languages"; case .country: "/json/countries"; case .tag: "/json/tags" }
        return LiveRadioRules.facets(try await get(path, items), kind: kind)
    }

    /// Tells the directory a station was played (its popularity count); best effort, never retried.
    func countClick(_ id: String) async {
        let host = Self.mirrors[preferred]
        guard let u = URL(string: "https://\(host)/json/url/\(id)") else { return }
        _ = try? await fetch(u)
    }

    private func get(_ path: String, _ items: [URLQueryItem]) async throws -> Data {
        var c = URLComponents(); c.path = path; c.queryItems = items
        let key = c.string ?? path
        if let hit = cache[key], now().timeIntervalSince(hit.at) < Self.lifetime { return hit.data }
        if let running = inFlight[key] { return try await running.value }
        let task = Task { try await self.fromMirrors(path, items) }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let data = try await task.value
        cache[key] = (now(), data)
        if cache.count > Self.cacheLimit, let oldest = cache.min(by: { $0.value.at < $1.value.at })?.key { cache[oldest] = nil }
        return data
    }

    private func fromMirrors(_ path: String, _ items: [URLQueryItem]) async throws -> Data {
        let n = Self.mirrors.count
        for step in 0..<n {
            try Task.checkCancellation()
            let i = (preferred + step) % n
            var c = URLComponents(); c.scheme = "https"; c.host = Self.mirrors[i]; c.path = path; c.queryItems = items
            guard let u = c.url else { continue }
            requests += 1
            if let data = try? await fetch(u) { preferred = i; return data }
        }
        throw LiveRadioError.unreachable
    }
}
