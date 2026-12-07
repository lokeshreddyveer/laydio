import Foundation

/// What an item of Listen Now shows about the language it is in, and whether it fits the languages the person plays. Pure, the same rule for every language.
///
/// A singer or composer who works in several languages ("fans of X also play", "playlists with X", X's new album) brings answers in all of them; a person who plays X in one language must not
/// be offered the others. An item is judged only by what is known about the item itself, most reliable first:
///  - the language its source states;
///  - the language MusicBrainz records for the song's work, when it has been checked (`verified`, by track uid; never a guess);
///  - the writing of its text, when that is a language's own script;
///  - a language named in its text as a label: in brackets or after a dash ("(Telugu)", "- Tamil"), next to a word about music ("Tamil hits", "Hindi love songs"), or as the last word.
/// Latin letters with no such label say nothing, and an item that says nothing is kept. The artist never decides a song's language: a singer of several languages keeps every song not shown to be
/// in another language.
enum HomeLanguageEvidence {
    /// Words that make a language name next to them a label of the music, not part of a title.
    static let musicWords: Set<String> = ["song", "songs", "hit", "hits", "version", "movie", "movies", "film", "films", "album", "albums", "music", "melodies", "melody",
                                          "dubbed", "cover", "covers", "remix", "remixes", "mix", "playlist", "top", "best", "love", "romantic", "sad", "party", "dance",
                                          "devotional", "folk", "classical", "pop", "rap", "hiphop", "lofi", "jukebox", "collection", "superhits", "evergreen", "latest", "new", "old"]

    /// Folded language names (English names of every language the app knows, and the native names that are single words) to the language. Plain Latin script is not a language.
    static let names: [String: MusicLanguage] = {
        var out: [String: MusicLanguage] = [:]
        for l in MusicLanguage.allCases where l != .latin {
            let english = fold(l.englishName)
            // a one-word name of four letters or more: shorter names ("Ga", "Yi") are ordinary words in titles
            // a name with a hyphen or an apostrophe cannot be read as one word: such languages are found by their script or a source's statement, not by name
            if english.count >= 4, english.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }), out[english] == nil { out[english] = l }
            if let native = l.nativeName.map(fold), native.count >= 2, native.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }), out[native] == nil { out[native] = l }
        }
        return out
    }()

    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased() }

    private static func words(_ s: String) -> [String] {
        fold(s).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// The languages a text names as a label (see the type's rules). Empty when it names none.
    static func named(in text: String) -> Set<MusicLanguage> {
        guard !text.isEmpty else { return [] }
        var out = Set<MusicLanguage>()
        // In brackets or after a dash: the label part of a title ("Song (Telugu)", "Album - Tamil").
        for tag in MusicCandidateRules.versionTags(title: text) where tag.hasPrefix("lang:") {
            if let l = names[String(tag.dropFirst(5))] { out.insert(l) }
        }
        let w = words(text)
        for (i, word) in w.enumerated() {
            guard let l = names[word] else { continue }
            let before = i > 0 ? w[i - 1] : nil, after = i + 1 < w.count ? w[i + 1] : nil
            if i == w.count - 1 && w.count > 1 { out.insert(l); continue }
            if let a = after, musicWords.contains(a) { out.insert(l); continue }
            if let b = before, musicWords.contains(b), b != "new", b != "old" { out.insert(l) }
        }
        return out
    }

    /// What a song shows about its language: its source's statement, else its own script, else languages named in its title or album.
    static func languages(of track: MusicTrack, verified: [String: [String]] = [:]) -> Set<MusicLanguage> {
        if let s = MusicLanguageDetector.stated(track), s != .latin { return [s] }
        if let v = verified[track.uid], !v.isEmpty { return Set(v.compactMap { MusicLanguage(rawValue: $0) }) }
        if let seen = MusicLanguageDetector.language(of: [track.title, track.album?.title ?? ""].joined(separator: " ")), seen != .latin {
            // a label in the text can settle which language of a shared script it is; otherwise every language written so stays possible
            let group = sharing(seen)
            let label = named(in: track.title).union(named(in: track.album?.title ?? "")).intersection(group)
            return label.isEmpty ? group : label
        }
        return named(in: track.title).union(named(in: track.album?.title ?? ""))
    }

    /// What an item of the page shows about its language (a song, an album, a playlist, an artist or a mix).
    static func languages(of item: HomeItem, verified: [String: [String]] = [:]) -> Set<MusicLanguage> {
        if let t = item.track { return languages(of: t, verified: verified) }
        if let a = item.album {
            if let stated = a.creditBundle?.hints?.language, let s = MusicLanguage(stated: stated), s != .latin { return [s] }
            if let seen = MusicLanguageDetector.language(of: a.title), seen != .latin { let g = sharing(seen), l = named(in: a.title).intersection(g); return l.isEmpty ? g : l }
            return named(in: a.title)
        }
        if let seen = MusicLanguageDetector.language(of: item.title), seen != .latin { let g = sharing(seen), l = named(in: item.title).intersection(g); return l.isEmpty ? g : l }
        return named(in: item.title)
    }

    /// Every language written in the script `seen` stands for. A script is not a language: Devanagari is Hindi, Marathi, Nepali, Sanskrit and more; Arabic letters are Arabic, Urdu, Persian;
    /// Cyrillic is Russian, Ukrainian, Bulgarian. Only a script one language has to itself (Telugu, Tamil, Korean...) names that language.
    static func sharing(_ seen: MusicLanguage) -> Set<MusicLanguage> {
        let group = Set(MusicLanguage.allCases.filter { $0 != .latin && ($0 == seen || $0.script == seen || $0.script == seen.script && seen.script != .latin) })
        return group.isEmpty ? [seen] : group
    }

    /// True when the item may be shown to a person who plays `person` (language raw values). An item that shows no language fits; one that shows languages fits only when one of them
    /// is the person's (a song in a script shared by several languages fits a person who plays any language of that script). A person whose languages are not known yet is shown everything.
    static func fits(_ item: HomeItem, person: Set<String>, verified: [String: [String]] = [:]) -> Bool {
        guard !person.isEmpty else { return true }
        // Only strong evidence can leave an item out: what its source states, what MusicBrainz records for the sung work, or a language label in its text. The writing of a title
        // is about the text, not the recording (MusicBrainz keeps the release's text language and script apart from the work's lyrics language), so script alone never removes anything.
        guard isStrong(item, verified: verified) else { return true }
        let shown = languages(of: item, verified: verified)
        guard !shown.isEmpty else { return true }
        // the item fits when any language it may be in is one the person plays (a shared script keeps every language written so)
        return shown.contains { person.contains($0.rawValue) }
    }

    /// True when what is known of the item's language comes from more than the writing of its text.
    static func isStrong(_ item: HomeItem, verified: [String: [String]] = [:]) -> Bool {
        if let t = item.track {
            if let s = MusicLanguageDetector.stated(t), s != .latin { return true }
            if let v = verified[t.uid], !v.isEmpty { return true }
            return !named(in: t.title).union(named(in: t.album?.title ?? "")).isEmpty
        }
        if let a = item.album {
            if let stated = a.creditBundle?.hints?.language, let s = MusicLanguage(stated: stated), s != .latin { return true }
            return !named(in: a.title).isEmpty
        }
        return !named(in: item.title).isEmpty
    }

    /// The languages the person plays: every language their counted songs are known to be in (plain Latin script is not one).
    /// A language known only from a shared script (the page counts Devanagari songs as Hindi) stands for every language written so, so a Marathi listener is not taken for a Hindi-only one.
    static func person(_ taste: HomeTaste) -> Set<String> {
        let known = taste.bucketShare.filter { !$0.key.isEmpty && $0.key != MusicLanguage.latin.rawValue && $0.value > 0 }.keys.compactMap { MusicLanguage(rawValue: $0) }
        return Set(known.flatMap { sharing($0) }.map(\.rawValue))
    }

    /// The language the person plays most, when one is known: searches seeded by an artist ask for it, so a singer of several languages answers in the person's.
    static func main(_ taste: HomeTaste) -> MusicLanguage? {
        taste.bucketShare.filter { !$0.key.isEmpty && $0.key != MusicLanguage.latin.rawValue }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .first.flatMap { MusicLanguage(rawValue: $0.key) }
    }

    /// Next-to-what-you-play items for a person: each item on what it shows itself (see the type). Nothing is concluded from the artist it comes from.
    static func adjacent(_ items: [HomeItem], person: Set<String>, verified: [String: [String]] = [:]) -> [HomeItem] {
        items.filter { fits($0, person: person, verified: verified) }
    }

    /// The languages MusicBrainz has verified for songs (uid -> language raw values), from what is already checked: reading this sends nothing.
    static func verified(_ evidence: [String: ExploreRecordingEvidence]) -> [String: [String]] {
        evidence.compactMapValues { e -> [String]? in
            guard e.isVerified, e.conflicts.isEmpty else { return nil }
            let l = e.languages.compactMap { ExploreMusicBrainzLanguage.musicLanguage(iso3: $0)?.rawValue }
            return l.isEmpty ? nil : l
        }
    }
}

/// Listen Now's use of the MusicBrainz language check: read what is checked while composing (no request), and after the page is composed check a few unlabelled songs in the background,
/// paced by the app's request governor and remembered on disk, so the next compose knows them. Each song is asked once; a recording MusicBrainz cannot place stays unknown.
@MainActor
enum HomeVerifiedLanguages {
    /// At most this many songs are queued for checking after one compose.
    static let perCompose = 8

    static func read(_ tracks: [MusicTrack]) async -> [String: [String]] {
        HomeLanguageEvidence.verified(await ExploreModel.sharedVerifier.evidence(for: tracks))
    }

    static func queue(_ tracks: [MusicTrack]) {
        guard !tracks.isEmpty else { return }
        let verifier = ExploreModel.sharedVerifier
        Task(priority: .background) {
            let todo = Array(await verifier.unchecked(tracks).prefix(perCompose))
            if !todo.isEmpty { await verifier.verify(todo) }
        }
    }
}
