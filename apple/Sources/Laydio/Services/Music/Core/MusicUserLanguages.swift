import Foundation

/// The listener's languages in the order every suggestion uses them (an album's "More by" and editions, related albums, artists, films and songs, a song's
/// suggestions), as the recommender's language keys ("telugu", "tamil", ...). Read from any thread.
///
/// Order: the CURRENT SESSION first (the languages of what the person just chose to play: start a Tamil album and Tamil leads, even for a Telugu
/// listener), then the languages they chose in Settings, then their long-term listening. The session follows the actual listening: it lasts while
/// music plays and for `idleGap` after it stops, a new album or playlist replaces it at once, a song picked from the queue moves its language to the
/// front at once, and "Stop playback" ends it. Autoplay rows keep it alive without changing it.
/// Personalisation only reorders suggestions: it never hides an item, and search results and catalogue lists keep their own order.
enum MusicUserLanguages {
    private struct State: Sendable {
        var session: [String] = []
        /// The last listening activity: a start, a pick, or the moment playback paused.
        var sessionAt: Date = .distantPast
        var listening = false
        var explicit: [String] = []
        var history: [String] = []
    }
    private static let state = Locked(State())
    /// How long the session survives once nothing is playing (a pause, a closed app). While music plays it never runs out.
    static let idleGap: TimeInterval = 30 * 60

    /// Session, then chosen, then history; each language once. Empty when nothing is known (then nothing is reordered).
    static var ranked: [String] { ranked(at: Date()) }

    static func ranked(at now: Date) -> [String] {
        let s = state.value
        let alive = s.listening || now.timeIntervalSince(s.sessionAt) <= idleGap
        return merge(session: alive ? s.session : [], explicit: s.explicit, history: s.history)
    }

    static func merge(session: [String], explicit: [String], history: [String]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for k in session + explicit + history where seen.insert(k).inserted { out.append(k) }
        return out
    }

    /// Long-term listening, from the history (newest 300 plays).
    static func refresh(from history: [MusicTrack]) {
        let h = ranking(from: history, minCount: 3)
        state.withLock { $0.history = h }
    }

    /// The languages chosen in Settings (Music Languages). Unordered there, so in a fixed order.
    static func setChosen(_ languages: Set<String>) {
        let e = languages.map(MusicRecLanguage.key).filter { $0 != MusicLanguage.latin.rawValue }.sorted()
        state.withLock { $0.explicit = e }
    }

    /// The person started something to play (an album, a playlist, a queue): its languages lead from now on. A list whose language cannot be told
    /// clears the session, so an earlier album's language does not linger over an English one.
    static func noteSession(_ tracks: [MusicTrack], at now: Date = Date()) {
        let s = ranking(from: Array(tracks.prefix(24)), minCount: 1)
        state.withLock { $0.session = s; $0.sessionAt = now }
    }

    /// Playback started or paused. Playing keeps the session alive; the idle clock starts when it stops.
    static func noteListening(_ playing: Bool, at now: Date = Date()) {
        state.withLock { $0.listening = playing; $0.sessionAt = now }
    }

    /// The person picked a song in the queue: its language (when it can be told) leads from now on, ahead of the rest of the session.
    static func notePicked(_ track: MusicTrack, at now: Date = Date()) {
        guard let k = ranking(from: [track], minCount: 1).first else { state.withLock { $0.sessionAt = now }; return }
        state.withLock { $0.session = [k] + $0.session.filter { $0 != k }; $0.sessionAt = now }
    }

    /// "Stop playback": the listening session is over; suggestions go back to the chosen and long-term languages at once.
    static func endSession() {
        state.withLock { $0.session = []; $0.listening = false; $0.sessionAt = .distantPast }
    }

    /// Languages heard at least `minCount` times, most first. Latin-script songs whose language is not stated are not counted (the writing system does
    /// not say which language they are).
    /// How many of the newest plays say what the person listens to.
    static let historyWindow = 300

    static func ranking(from tracks: [MusicTrack], minCount: Int = 3) -> [String] {
        MusicLanguageProfile.build(from: Array(tracks.prefix(historyWindow))).found(minCount: minCount).map { MusicRecLanguage.key($0.rawValue) }
    }

    /// Test hook: clears everything.
    static func reset() { state.value = State() }

    /// Where a language stands: 0 for the most-listened, then the next; a suggestion whose language is not known comes after all of them, and one in
    /// another language after that.
    static func rank(_ language: String?, in ranked: [String]) -> Int {
        guard let language, !language.isEmpty else { return ranked.count }
        let key = MusicRecLanguage.key(language)
        // "latin" is a writing system, not a language: such a song could be in any of them, so it counts as not known.
        if key == MusicLanguage.latin.rawValue { return ranked.count }
        return ranked.firstIndex(of: key) ?? ranked.count + 1
    }

    /// The best rank among several languages (an album with songs in two of them).
    static func rank(_ languages: Set<String>, in ranked: [String]) -> Int {
        languages.isEmpty ? ranked.count : languages.map { rank($0, in: ranked) }.min() ?? ranked.count
    }

    /// The same items with the listener's languages first; within a language the incoming order (relevance, the composer, the count) is kept.
    static func languageFirst<T>(_ items: [T], ranked: [String] = ranked, language: (T) -> String?) -> [T] {
        guard !ranked.isEmpty, items.count > 1 else { return items }
        let ranks: [Int] = items.map { rank(language($0), in: ranked) }
        let order: [Int] = items.indices.sorted { (a: Int, b: Int) -> Bool in ranks[a] != ranks[b] ? ranks[a] < ranks[b] : a < b }
        return order.map { items[$0] }
    }
}
