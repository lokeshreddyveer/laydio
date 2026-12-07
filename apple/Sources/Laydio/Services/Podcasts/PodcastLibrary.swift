import Foundation
import Observation

/// An episode as the player and the lists keep it: enough to play it and show it without reading the feed again.
struct PodcastEpisodeRef: Codable, Equatable, Identifiable, Sendable {
    var id: String { itemID }
    var itemID: String
    var title: String
    var audioURL: URL
    var showTitle: String
    var feedURL: URL
    var artwork: URL?
    var duration: TimeInterval?
    var published: Date?
    var summary = ""
    var chaptersURL: URL?
    var transcriptURL: URL?
    /// The feed's own id for the episode (its `<guid>`), when it has one apart from the audio address. Progress follows it when a host moves the file.
    var guid: String?

    init(_ e: PodcastEpisode, show: PodcastSubscription, showArtwork: URL? = nil) {
        itemID = e.itemID; title = e.title; audioURL = e.audioURL; showTitle = show.title; feedURL = show.feedURL
        artwork = e.artwork ?? showArtwork ?? show.artwork; duration = e.duration; published = e.published; summary = e.displaySummary
        chaptersURL = e.chaptersURL; transcriptURL = e.transcriptURL
        guid = e.id == e.audioURL.absoluteString ? nil : e.id
    }
}

/// When an episode counts as finished. A short accidental play never does: only nearly all of it heard, or the last 45 seconds of a long one.
enum PodcastCompletion {
    static let fraction = 0.95
    static let tail: TimeInterval = 45

    static func isComplete(position: TimeInterval, duration: TimeInterval?) -> Bool {
        guard let d = duration, d > 0, position.isFinite, position > 0 else { return false }
        if position / d >= fraction { return true }
        return d >= 600 && d - position <= tail
    }

    /// Time left, for the rows ("12 min left"); nil when the length is unknown.
    static func remaining(position: TimeInterval, duration: TimeInterval?) -> TimeInterval? {
        guard let d = duration, d > 0 else { return nil }
        return max(0, d - position)
    }
}

/// How far an episode got.
struct PodcastProgress: Codable, Equatable, Sendable {
    var position: TimeInterval
    var duration: TimeInterval?
    var played: Bool
    var updated: Date
    var fraction: Double { guard let d = duration, d > 0 else { return 0 }; return min(1, max(0, position / d)) }
}

/// Speed and skips for one show; nil means "as for every show".
struct PodcastShowSettings: Codable, Equatable, Sendable {
    var speed: Double?
    var skipBack: Int?
    var skipForward: Int?
    var skipIntro: Int?
    var isEmpty: Bool { speed == nil && skipBack == nil && skipForward == nil && skipIntro == nil }
}

struct PodcastPlaybackPrefs: Codable, Equatable, Sendable {
    var speed = 1.0
    var skipBack = 15
    var skipForward = 30
}

/// What the Podcasts screens remember on this Mac: played state and place of each episode, recently played, the Up Next queue, per-show settings and
/// which new episodes the person has seen. One JSON value in preferences. Library playback never touches it.
@MainActor @Observable
final class PodcastLibrary {
    private struct Stored: Codable {
        var progress: [String: PodcastProgress] = [:]
        var recents: [PodcastEpisodeRef] = []
        var queue: [PodcastEpisodeRef] = []
        var shows: [String: PodcastShowSettings] = [:]
        var prefs = PodcastPlaybackPrefs()
        var latest: [String: Date] = [:]
        var seen: [String: Date] = [:]
        // Added later: optional, so a library saved before them still decodes.
        /// guid → the item id its progress is kept under.
        var guids: [String: String]?
        /// After an episode ends with Up Next empty, go on with the show's next episode (on unless turned off).
        var continueShow: Bool?
        /// The feed's declared language, per show, as last read. Only what the feed said; nothing is inferred.
        var languages: [String: String]?
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key = "podcasts.library.v1"
    private var stored: Stored { didSet { save(); revision &+= 1 } }
    /// Goes up with every change (a place kept, an episode marked played, the queue): a view whose own filter depends on progress keys on it.
    private(set) var revision = 0
    static let recentLimit = 40
    static let speeds: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        stored = defaults.data(forKey: "podcasts.library.v1").flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
    }

    private func save() { defaults.set(try? JSONEncoder().encode(stored), forKey: key) }

    // MARK: progress

    func progress(_ itemID: String) -> PodcastProgress? { stored.progress[itemID] }
    func isPlayed(_ itemID: String) -> Bool { stored.progress[itemID]?.played ?? false }

    /// The episode's progress, found by its address or, when the host moved the file, by its guid.
    func progress(of e: PodcastEpisode) -> PodcastProgress? {
        if let p = stored.progress[e.itemID] { return p }
        guard e.id != e.audioURL.absoluteString, let old = stored.guids?[e.id] else { return nil }
        return stored.progress[old]
    }
    func progress(of ref: PodcastEpisodeRef) -> PodcastProgress? {
        if let p = stored.progress[ref.itemID] { return p }
        return ref.guid.flatMap { stored.guids?[$0] }.flatMap { stored.progress[$0] }
    }

    /// The key progress is written under: the current address; an entry kept under an older address of the same guid moves to it.
    private func key(_ ref: PodcastEpisodeRef) -> String {
        guard let g = ref.guid else { return ref.itemID }
        var aliases = stored.guids ?? [:]
        if let old = aliases[g], old != ref.itemID, stored.progress[ref.itemID] == nil, let moved = stored.progress[old] {
            stored.progress[ref.itemID] = moved; stored.progress[old] = nil
        }
        if aliases[g] != ref.itemID { aliases[g] = ref.itemID; stored.guids = aliases }
        return ref.itemID
    }

    func setPosition(_ ref: PodcastEpisodeRef, position: TimeInterval, duration: TimeInterval?) {
        let k = key(ref)
        // One change to the stored library: one save and one notice to the views (the place and the recents used to be four of each).
        var next = stored
        var p = next.progress[k] ?? PodcastProgress(position: 0, duration: nil, played: false, updated: Date())
        p.position = position; p.duration = duration ?? p.duration ?? ref.duration; p.updated = Date()
        next.progress[k] = p
        Self.remember(ref, in: &next.recents)
        stored = next
    }

    func markPlayed(_ ref: PodcastEpisodeRef, _ played: Bool) {
        let k = key(ref)
        var p = stored.progress[k] ?? PodcastProgress(position: 0, duration: ref.duration, played: false, updated: Date())
        p.played = played; p.updated = Date()
        if played { p.position = 0 }
        stored.progress[k] = p
        if played { stored.queue.removeAll { $0.itemID == ref.itemID } }
    }

    /// Forgets the place and the played mark: the episode starts again from the beginning.
    func restart(_ ref: PodcastEpisodeRef) {
        let k = key(ref)
        guard var p = stored.progress[k] else { return }
        p.position = 0; p.played = false; p.updated = Date()
        stored.progress[k] = p
    }

    /// Where to start this episode: its saved place unless it is played or barely begun; else after the show's intro skip.
    func startPosition(_ ref: PodcastEpisodeRef) -> TimeInterval {
        if let p = progress(of: ref), !p.played, p.position > 10 { return p.position }
        return TimeInterval(settings(for: ref.feedURL).skipIntro ?? 0)
    }

    // MARK: follow-on and languages

    var continuesShow: Bool { get { stored.continueShow ?? true } set { stored.continueShow = newValue } }

    func noteLanguage(_ code: String?, for feed: URL) {
        let k = feed.absoluteString
        guard stored.languages?[k] != code else { return }
        var all = stored.languages ?? [:]; all[k] = code; stored.languages = all
    }
    /// The language the show's feed declared (base code), or nil when it never said or has not been read.
    func language(of feed: URL) -> String? { stored.languages?[feed.absoluteString] }

    // MARK: recents

    private static func remember(_ ref: PodcastEpisodeRef, in list: inout [PodcastEpisodeRef]) {
        list.removeAll { $0.itemID == ref.itemID }
        list.insert(ref, at: 0)
        if list.count > recentLimit { list.removeLast(list.count - recentLimit) }
    }
    func recents() -> [PodcastEpisodeRef] { stored.recents }
    /// Episodes begun and not finished, newest first.
    func continueListening(limit: Int = 12) -> [(ref: PodcastEpisodeRef, progress: PodcastProgress)] {
        stored.recents.compactMap { r in progress(of: r).flatMap { $0.played || $0.position < 10 ? nil : (r, $0) } }.prefix(limit).map { $0 }
    }
    func clearRecents() { stored.recents = [] }

    // MARK: queue

    var queue: [PodcastEpisodeRef] { stored.queue }
    func addToQueue(_ ref: PodcastEpisodeRef) { stored.queue.removeAll { $0.itemID == ref.itemID }; stored.queue.append(ref) }
    func playNext(_ ref: PodcastEpisodeRef) { stored.queue.removeAll { $0.itemID == ref.itemID }; stored.queue.insert(ref, at: 0) }
    func removeFromQueue(_ itemID: String) { stored.queue.removeAll { $0.itemID == itemID } }
    func moveInQueue(from: IndexSet, to: Int) { stored.queue.move(fromOffsets: from, toOffset: to) }
    func clearQueue() { stored.queue = [] }
    /// Takes the next episode off the front of the queue.
    func popQueue() -> PodcastEpisodeRef? { stored.queue.isEmpty ? nil : stored.queue.removeFirst() }

    // MARK: settings

    var prefs: PodcastPlaybackPrefs { get { stored.prefs } set { stored.prefs = newValue } }
    func settings(for feed: URL) -> PodcastShowSettings { stored.shows[feed.absoluteString] ?? PodcastShowSettings() }
    func setSettings(_ s: PodcastShowSettings, for feed: URL) { stored.shows[feed.absoluteString] = s.isEmpty ? nil : s }
    func speed(for feed: URL) -> Double { settings(for: feed).speed ?? stored.prefs.speed }
    func skipBack(for feed: URL) -> Int { settings(for: feed).skipBack ?? stored.prefs.skipBack }
    func skipForward(for feed: URL) -> Int { settings(for: feed).skipForward ?? stored.prefs.skipForward }

    // MARK: new episodes

    /// The newest episode date of a followed show was read. The first time it is only noted (nothing is "new" yet).
    func noteLatest(_ date: Date?, for feed: URL) {
        guard let date else { return }
        let k = feed.absoluteString
        stored.latest[k] = date
        if stored.seen[k] == nil { stored.seen[k] = date }
    }
    func markSeen(_ feed: URL) { let k = feed.absoluteString; if let l = stored.latest[k] { stored.seen[k] = l } }
    func hasNewEpisode(_ feed: URL) -> Bool {
        let k = feed.absoluteString
        guard let l = stored.latest[k], let s = stored.seen[k] else { return false }
        return l > s
    }
}
