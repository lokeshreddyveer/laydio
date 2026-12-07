import Foundation

// What a typed search asks for, read with fixed rules only: a language named in the words, a decade or year, the role of a person (composer, music
// director, singer, lyricist), a film, two people together, a mood word, and the words left over. Nothing is guessed from outside the words, no model
// is asked, and nothing here removes a result: these signals only order what the sources actually returned.

/// One reading of the words typed. Pure and Sendable, so it is worked out once per search and carried into the ranking off the main actor.
struct MusicSearchIntent: Equatable, Sendable {
    enum Role: String, Sendable, Hashable { case composer, singer, lyricist }

    /// The words as typed.
    var raw: String
    /// The words left once the language, decade, role, mood and music nouns are taken out: who or what is being searched for.
    var core: String
    /// A language the words name ("Telugu", "తెలుగు", "Hindi songs").
    var language: MusicLanguage?
    /// A decade or a single year ("90s", "1990s", "2000s", "1995").
    var years: ClosedRange<Int>?
    var roles: Set<Role> = []
    /// The words ask for films or soundtracks ("film", "movie", "soundtrack", "OST").
    var wantsFilms = false
    /// A mood word ("melodies", "romantic", "devotional"); asked of the sources, never used to drop a result.
    var mood: String?
    /// Two or more people searched together ("Sid Sriram and Anirudh").
    var people: [String] = []

    /// The words read as something more than a name: a language, a decade, a role, a mood, films or a pair of people.
    var isNatural: Bool { language != nil || years != nil || !roles.isEmpty || mood != nil || wantsFilms || people.count > 1 }

    /// What the sources are asked: the core words, with the mood word kept (it is part of what the sources can match) and the language word kept when
    /// nothing else is left ("Telugu melodies"). The full words when nothing was read out of them.
    var ask: String {
        guard isNatural else { return raw }
        var parts: [String] = []
        if !core.isEmpty { parts.append(people.count > 1 ? people.joined(separator: " ") : core) }
        if let mood { parts.append(mood) }
        if core.isEmpty, let language { parts.insert(language.englishName, at: 0) }
        let out = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return out.isEmpty ? raw : out
    }

    // MARK: word lists (data: a new word is one more entry and one more test)

    /// Nouns that only say "music": dropped from what is asked.
    static let musicNouns: Set<String> = ["song", "songs", "track", "tracks", "music", "hits", "hit", "album", "albums", "audio", "jukebox", "collection", "best", "top", "of", "the", "all", "by", "from", "in"]
    static let moods: Set<String> = ["melody", "melodies", "romantic", "love", "sad", "devotional", "folk", "dance", "party", "classical", "duets", "duet", "item", "mass", "lullaby", "patriotic", "ghazal", "ghazals", "qawwali", "bhajan", "bhajans"]
    static let filmWords: Set<String> = ["film", "films", "movie", "movies", "soundtrack", "soundtracks", "ost", "cinema"]
    static let roleWords: [String: Role] = [
        "composer": .composer, "composers": .composer, "composed": .composer, "md": .composer,
        "singer": .singer, "singers": .singer, "sung": .singer, "vocals": .singer,
        "lyricist": .lyricist, "lyricists": .lyricist, "lyrics": .lyricist, "written": .lyricist
    ]
    /// Two-word role phrases, read before single words.
    static let rolePhrases: [(String, Role)] = [("music director", .composer), ("music directors", .composer), ("music by", .composer), ("sung by", .singer), ("lyrics by", .lyricist), ("written by", .lyricist)]
    /// What joins two people.
    static let joiners: Set<String> = ["and", "&", "x", "with", "feat", "ft", "+"]

    // MARK: reading

    static func parse(_ text: String) -> MusicSearchIntent {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var intent = MusicSearchIntent(raw: typed, core: typed)
        guard !typed.isEmpty else { return intent }
        // Lower case, accents kept for the language names in their own scripts; apostrophes in "'90s" and "90's" dropped.
        var lowered = typed.lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
        for (phrase, role) in rolePhrases where lowered.contains(phrase) {
            intent.roles.insert(role)
            lowered = lowered.replacingOccurrences(of: phrase, with: " ")
        }
        let words = lowered.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" }).map(String.init)
        var kept: [String] = []
        for w in words {
            if intent.language == nil, let l = language(named: w) { intent.language = l; continue }
            if intent.years == nil, let y = years(w) { intent.years = y; continue }
            if let r = roleWords[w] { intent.roles.insert(r); continue }
            if filmWords.contains(w) { intent.wantsFilms = true; continue }
            if intent.mood == nil, moods.contains(w) { intent.mood = w; continue }
            kept.append(w)
        }
        // Music nouns go only when something else was read too, so a title such as "Love Songs" or "Top Gun" is still searched as typed.
        let read = intent.language != nil || intent.years != nil || !intent.roles.isEmpty || intent.wantsFilms || intent.mood != nil
        if read || kept.contains(where: { joiners.contains($0) }) { kept.removeAll { musicNouns.contains($0) } }
        // "A and B": two people only when each side has a name; a joiner at either end is just a word.
        var groups: [[String]] = [[]]
        for w in kept { if joiners.contains(w) { groups.append([]) } else { groups[groups.count - 1].append(w) } }
        let names = groups.map { $0.joined(separator: " ") }.filter { $0.count >= 2 }
        if names.count >= 2, groups.allSatisfy({ !$0.isEmpty }) {
            intent.people = names
            intent.core = kept.filter { !joiners.contains($0) }.joined(separator: " ")
        } else {
            intent.core = read ? kept.joined(separator: " ") : typed
        }
        // A mood word alone is a title ("Melody"), not a mood: searched as typed.
        if intent.core.isEmpty, intent.language == nil, intent.years == nil, intent.roles.isEmpty, !intent.wantsFilms { return MusicSearchIntent(raw: typed, core: typed) }
        return intent
    }

    /// A language named by its English name, its own name or its code word ("telugu", "తెలుగు", "hindi", "हिन्दी"). Never a two-letter code: "te" and
    /// "hi" are words. "Latin" is a genre, never a language here.
    static func language(named word: String) -> MusicLanguage? {
        guard word.count >= 3, word != "latin" else { return nil }
        if let hit = nameTable[word] { return hit }
        return nil
    }

    private static let nameTable: [String: MusicLanguage] = {
        var m: [String: MusicLanguage] = [:]
        for l in MusicLanguage.pickable {
            m[l.englishName.lowercased()] = l
            m[l.rawValue.lowercased()] = l
            if let n = l.nativeName?.lowercased() { m[n] = l }
        }
        // English names that people write more than one way.
        for (alias, raw) in [("bangla", "bengali"), ("panjabi", "punjabi"), ("oriya", "or"), ("farsi", "fa"), ("tagalog", "fil"), ("mandarin", "zh"), ("chinese", "zh")] {
            if let l = MusicLanguage(stated: raw) { m[alias] = l }
        }
        return m
    }()

    /// "90s", "1990s", "2000s", "2010s", "80s" as a decade; a four-digit year from 1900 to 2099 as that year.
    static func years(_ word: String) -> ClosedRange<Int>? {
        let w = word.hasSuffix("s") ? String(word.dropLast()) : word
        guard !w.isEmpty, w.allSatisfy(\.isNumber), let n = Int(w) else { return nil }
        if word.hasSuffix("s") {
            if w.count == 2, n % 10 == 0 { let start = (n >= 30 ? 1900 : 2000) + n; return start...(start + 9) }
            if w.count == 4, n % 10 == 0, (1900...2090).contains(n) { return n...(n + 9) }
            return nil
        }
        if w.count == 4, (1900...2099).contains(n) { return n...n }
        return nil
    }
}

// MARK: - ranking signals

/// What the ranking knows besides the words: the intent, the person's soft language signals, and what is on this device. Plain values, so ranking stays pure.
struct MusicSearchRankContext: Sendable {
    var intent: MusicSearchIntent
    /// Languages of what is playing now and was played lately: a soft signal only.
    var sessionLanguages: [MusicLanguage] = []
    /// Languages the person listens to over time: a softer signal still.
    var preferredLanguages: [MusicLanguage] = []
    /// Songs held on this device (liked, in a playlist, downloaded): a small nudge, never above a better match.
    var localUIDs: Set<String> = []

    static func plain(_ words: String) -> MusicSearchRankContext { MusicSearchRankContext(intent: MusicSearchIntent.parse(words)) }

    // Points beside the match score (which runs to about 1,100). An exact title is locked above everything by `exactLock`.
    static let exactLock = 5_000
    static let languageStated = 320, languageScript = 140, languageMismatch = -260
    static let roleMatch = 220, personMatch = 140, allPeople = 160
    static let yearMatch = 180, yearMismatch = -120
    static let sessionLanguage = 45, preferredLanguage = 25, local = 30

    /// How a song's language stands against the language asked for: stated by its source, only its writing system, or unknown.
    enum LanguageFit: Equatable { case stated, script, mismatch, unknown }

    /// Never from a singer, composer, country or a transliterated (Latin) title: what the source stated, else a non-Latin script in the title or album.
    static func languageFit(_ t: MusicTrack, asked: MusicLanguage) -> LanguageFit {
        if let s = MusicLanguageDetector.stated(t) { return s == asked ? .stated : .mismatch }
        let text = t.title + " " + (t.album?.title ?? "")
        if let script = MusicLanguageDetector.language(of: text), script != .latin {
            // A script names a family (Devanagari is Hindi, Marathi and more): a match is a hint; a different script is a mismatch only for scripts one language owns.
            if script == asked || script == asked.script { return .script }
            return asked.script != .latin && script != asked.script ? .mismatch : .unknown
        }
        return .unknown
    }

    static func languageFit(_ a: MusicAlbum, asked: MusicLanguage) -> LanguageFit {
        if let s = a.creditBundle?.hints?.language.flatMap({ MusicLanguage(stated: $0) }) { return s == asked ? .stated : .mismatch }
        if let script = MusicLanguageDetector.language(of: a.title), script != .latin, script == asked || script == asked.script { return .script }
        return .unknown
    }

    /// The year a song states: its source's year, else its album's release date.
    static func year(_ t: MusicTrack) -> Int? {
        if let y = t.hints?.year { return y }
        return t.album?.releaseDate.flatMap(year(of:))
    }
    static func year(of date: String) -> Int? { Int(date.prefix(4)).flatMap { (1900...2100).contains($0) ? $0 : nil } }

    /// Whether a credited name is one of the names searched (any script or spelling: the Latin skeletons are compared).
    static func sameName(_ a: String, _ b: String) -> Bool {
        let x = MusicGraphText.latin(a).replacingOccurrences(of: " ", with: ""), y = MusicGraphText.latin(b).replacingOccurrences(of: " ", with: "")
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || (min(x.count, y.count) >= 5 && (x.contains(y) || y.contains(x)))
    }

    /// The extra points for a song. Each signal is bounded; popularity and these nudges never lift a weaker match over an exact one.
    func bonus(_ t: MusicTrack) -> Int {
        var p = 0
        if MusicSearchRanker.matchTier(query: intent.raw, title: t.title, artist: t.artistLine) == 3 { p += Self.exactLock }
        if let asked = intent.language {
            switch Self.languageFit(t, asked: asked) {
            case .stated: p += Self.languageStated
            case .script: p += Self.languageScript
            case .mismatch: p += Self.languageMismatch
            case .unknown: break
            }
        } else if let l = MusicLanguageDetector.stated(t) {
            if sessionLanguages.contains(l) { p += Self.sessionLanguage } else if preferredLanguages.contains(l) { p += Self.preferredLanguage }
        }
        if let range = intent.years {
            if let y = Self.year(t) { p += range.contains(y) ? Self.yearMatch : Self.yearMismatch }
        }
        let credits = t.credits ?? []
        let billed = t.artists.map(\.name)
        let searched = intent.people.count > 1 ? intent.people : (intent.core.isEmpty ? [] : [intent.core])
        var found = 0
        for name in searched {
            let inBilling = billed.contains { Self.sameName($0, name) }
            let byRole = credits.filter { Self.sameName($0.name, name) }.map(\.role)
            if inBilling || !byRole.isEmpty { found += 1; if intent.people.count > 1 { p += Self.personMatch } }
            if !intent.roles.isEmpty, byRole.contains(where: { Self.role($0).map(intent.roles.contains) ?? false }) { p += Self.roleMatch }
        }
        if intent.people.count > 1, found == intent.people.count { p += Self.allPeople }
        if localUIDs.contains(t.uid) { p += Self.local }
        return p
    }

    func bonus(_ a: MusicAlbum) -> Int {
        var p = 0
        if MusicSearchRanker.normalise(a.title) == MusicSearchRanker.normalise(intent.raw) { p += Self.exactLock }
        if let asked = intent.language {
            switch Self.languageFit(a, asked: asked) {
            case .stated: p += Self.languageStated
            case .script: p += Self.languageScript
            case .mismatch: p += Self.languageMismatch
            case .unknown: break
            }
        }
        if let range = intent.years, let y = a.releaseDate.flatMap(Self.year(of:)) { p += range.contains(y) ? Self.yearMatch : Self.yearMismatch }
        if intent.wantsFilms, a.creditBundle?.hints?.film != nil { p += Self.roleMatch }
        return p
    }

    /// A credit role read as one of the searched roles. Composer and music director are one role to a searcher; they stay distinct in the credits themselves.
    static func role(_ r: MusicCreditRole) -> MusicSearchIntent.Role? {
        switch r {
        case .composer, .music: .composer
        case .singer: .singer
        case .lyricist, .writer: .lyricist
        default: nil
        }
    }
}

// MARK: - versions

/// What kind of version a song is, from its own title and its source's version field. Two versions are never the same recording, whatever their titles say.
enum MusicTrackVersion: String, Sendable, CaseIterable {
    case original, remaster, live, remix, instrumental, karaoke, cover, acoustic, reprise, slowed, lofi

    static func of(_ t: MusicTrack) -> MusicTrackVersion {
        if let v = t.hints?.version?.lowercased() {
            for k in allCases where k != .original && v.contains(k.rawValue) { return k }
        }
        let title = " " + MusicSearchScoring.tokens(t.title).joined(separator: " ") + " "
        let table: [(String, MusicTrackVersion)] = [
            (" karaoke ", .karaoke), (" instrumental ", .instrumental), (" remix ", .remix), (" mix ", .remix), (" live ", .live),
            (" remastered ", .remaster), (" remaster ", .remaster), (" cover ", .cover), (" acoustic ", .acoustic), (" unplugged ", .acoustic),
            (" reprise ", .reprise), (" slowed ", .slowed), (" reverb ", .slowed), (" lofi ", .lofi), (" lo fi ", .lofi)
        ]
        for (w, k) in table where title.contains(w) { return k }
        return .original
    }

    /// Whether two copies may be one result: the same ISRC, or the same title, artist and length AND the same version and stated language.
    static func sameRecording(_ a: MusicTrack, _ b: MusicTrack) -> Bool {
        if let x = a.isrc?.uppercased(), let y = b.isrc?.uppercased(), !x.isEmpty, !y.isEmpty { return x == y }
        guard of(a) == of(b) else { return false }
        if let la = MusicLanguageDetector.stated(a), let lb = MusicLanguageDetector.stated(b), la != lb { return false }
        if let fa = a.hints?.film, let fb = b.hints?.film, MusicSearchRanker.normalise(fa) != MusicSearchRanker.normalise(fb) { return false }
        return MusicSearchRanker.isSame(a, b)
    }
}

// MARK: - local search across scripts

/// Matches the words against local names in any script or romanisation ("ఆవారా", "Awaara" and "Avara" meet), for the instant local results.
enum MusicSearchLocalMatch {
    /// The words' Latin skeleton, worked out once per query.
    struct Key: Sendable { let folded: String; let latin: String; let tokens: [String]
        init(_ q: String) { folded = MusicGraphText.fold(q); latin = MusicGraphText.latin(q); tokens = latin.split(separator: " ").map(String.init) }
        var isEmpty: Bool { latin.isEmpty && folded.isEmpty }
    }

    /// 3 the whole name, 2 the name starts with or holds the words, 1 every word is in the text, 0 none.
    static func tier(_ key: Key, name: String, extra: String = "") -> Int {
        guard !key.isEmpty else { return 0 }
        let n = MusicGraphText.latin(name), f = MusicGraphText.fold(name)
        if n == key.latin || f == key.folded { return 3 }
        if n.hasPrefix(key.latin) || f.hasPrefix(key.folded) || n.contains(key.latin) || f.contains(key.folded) { return 2 }
        let hay = n + " " + MusicGraphText.latin(extra)
        return !key.tokens.isEmpty && key.tokens.allSatisfy { hay.contains($0) } ? 1 : 0
    }

    /// `tier` on text already prepared (see `MusicSearchLocalIndex.Entry`): the same answer without working the name out again.
    static func tier(_ key: Key, latin n: String, folded f: String, hay: String) -> Int {
        guard !key.isEmpty else { return 0 }
        if n == key.latin || f == key.folded { return 3 }
        if n.hasPrefix(key.latin) || f.hasPrefix(key.folded) || n.contains(key.latin) || f.contains(key.folded) { return 2 }
        return !key.tokens.isEmpty && key.tokens.allSatisfy { hay.contains($0) } ? 1 : 0
    }

    /// The songs whose title, artists or album hold the words, best first, at most `limit`. Equal tiers keep their order.
    /// With an index, each song's text is prepared once and reused across keystrokes; the pass stops early when its task is cancelled.
    static func tracks(_ pool: [MusicTrack], key: Key, limit: Int = 30, index: MusicSearchLocalIndex? = nil) -> [MusicTrack] {
        guard let entries = (index ?? MusicSearchLocalIndex()).entries(pool) else { return [] }
        var hits: [(Int, Int, MusicTrack)] = []
        for (i, t) in pool.enumerated() {
            if i & 1023 == 0, Task.isCancelled { return [] }
            let e = entries[i]
            let tier = max(tier(key, latin: e.title, folded: e.titleFolded, hay: e.hay),
                           tier(key, latin: e.artist, folded: e.artistFolded, hay: e.artist) >= 2 ? 1 : 0)
            if tier > 0 { hits.append((tier, i, t)) }
        }
        return hits.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.prefix(limit).map(\.2)
    }

    static func named<T>(_ items: [T], key: Key, name: (T) -> String, limit: Int = 12) -> [T] {
        items.enumerated().compactMap { i, x -> (Int, Int, T)? in let t = tier(key, name: name(x)); return t >= 2 ? (t, i, x) : nil }
            .sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.prefix(limit).map(\.2)
    }
}

/// Each song's search text, worked out once and kept by song id for as long as the search page lives. An entry is used only while the song's title,
/// artists and album are still the ones it was made from, so an edited song is never matched on old words; songs that left the pool are dropped.
final class MusicSearchLocalIndex: @unchecked Sendable {
    struct Entry: Sendable {
        let sourceTitle: String, sourceArtists: String, sourceAlbum: String
        let title: String, titleFolded: String, hay: String, artist: String, artistFolded: String

        init(_ t: MusicTrack) {
            sourceTitle = t.title; sourceArtists = t.artistLine; sourceAlbum = t.album?.title ?? ""
            title = MusicGraphText.latin(t.title); titleFolded = MusicGraphText.fold(t.title)
            hay = title + " " + MusicGraphText.latin(sourceArtists + " " + sourceAlbum)
            artist = MusicGraphText.latin(sourceArtists); artistFolded = MusicGraphText.fold(sourceArtists)
        }

        func matches(_ t: MusicTrack) -> Bool { sourceTitle == t.title && sourceArtists == t.artistLine && sourceAlbum == (t.album?.title ?? "") }
    }

    private let lock = NSLock()
    private var byID: [String: Entry] = [:]

    /// One entry per song of `pool`, in its order; nil when the task was cancelled part way (nothing is kept from an unfinished pass).
    func entries(_ pool: [MusicTrack]) -> [Entry]? {
        let known = lock.withLock { byID }
        var out: [Entry] = []
        out.reserveCapacity(pool.count)
        var changed = known.count != pool.count
        for (i, t) in pool.enumerated() {
            if i & 1023 == 0, Task.isCancelled { return nil }
            if let e = known[t.uid], e.matches(t) { out.append(e) }
            else { out.append(Entry(t)); changed = true }
        }
        if changed {
            var fresh: [String: Entry] = [:]
            fresh.reserveCapacity(pool.count)
            for (t, e) in zip(pool, out) { fresh[t.uid] = e }
            lock.withLock { byID = fresh }
        }
        return out
    }

    var count: Int { lock.withLock { byID.count } }
}
