import Foundation

/// Which shelves of Listen Now this person actually plays from, learned on the device and never sent anywhere. Each time a feed is shown, every shelf in it is
/// counted as shown; each time a song, album or mix is started from a shelf, that shelf is counted as engaged. The engine then moves shelves a few places up or down
/// by how well they do, with some seeded exploration so a shelf that has not had a chance is still tried (explore/exploit over shelf order, as in the carousel
/// and homepage bandits of Deezer and Spotify). Counts fade a little at every visit, so a taste that changes is followed.
struct HomeShelfAffinity: Codable, Sendable, Equatable {
    struct Stat: Codable, Sendable, Equatable { var shown = 0.0; var engaged = 0.0 }
    var stats: [String: Stat] = [:]
    /// The same count for single artists (the tile level): how often a song or card of this artist was shown and how often it was started.
    var artists: [String: Stat] = [:]

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stats = try c.decodeIfPresent([String: Stat].self, forKey: .stats) ?? [:]
        artists = try c.decodeIfPresent([String: Stat].self, forKey: .artists) ?? [:]
    }
    private enum CodingKeys: String, CodingKey { case stats, artists }

    static let maxArtists = 400

    /// A shelf's family: the kind of shelf, not the artist or language in it ("similarArtists-adele" and "similarArtists-queen" are one).
    static func key(of section: HomeSection) -> String {
        if section.kind == .genrePicks { return "genrePicks" }
        return String(section.id.split(separator: "-", maxSplits: 1).first ?? Substring(section.id))
    }

    /// Per-visit fade, and the least shown-count before the order is touched at all (a new listener keeps the designed order).
    static let fade = 0.97
    static let minEvidence = 8.0
    /// The most places a shelf moves, and how strongly a better-than-average shelf is pulled up.
    static let maxShift = 3.0

    mutating func noteShown(_ sections: [HomeSection]) {
        for k in stats.keys { stats[k]!.shown *= Self.fade; stats[k]!.engaged *= Self.fade }
        for s in sections where s.kind != .graph { stats[Self.key(of: s), default: Stat()].shown += 1 }
        for k in artists.keys { artists[k]!.shown *= Self.fade; artists[k]!.engaged *= Self.fade }
        var seen = Set<String>()
        for s in sections where s.kind != .graph { for i in s.items.prefix(8) where !i.artistKey.isEmpty && seen.insert(i.artistKey).inserted { artists[i.artistKey, default: Stat()].shown += 1 } }
        if artists.count > Self.maxArtists {
            let keep = artists.sorted { $0.value.shown != $1.value.shown ? $0.value.shown > $1.value.shown : $0.key < $1.key }.prefix(Self.maxArtists / 2)
            artists = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }

    mutating func noteEngaged(artistKey: String) { if !artistKey.isEmpty { artists[artistKey, default: Stat()].engaged += 1 } }

    /// A draw multiplier for one artist's tile: Thompson-style sampling of the chance this artist's tile is started (a Beta posterior on the counts, drawn with
    /// the page's seed, so the same page gets the same draw), against the average artist. An artist who has not had a chance is tried (the draw is wide); one shown
    /// many times and never started sinks; one started often rises. Held to 0.7...1.4 so a tile is moved, never removed. 1 until there is evidence.
    func tileFactor(artistKey: String, seed: UInt64) -> Double {
        let total = artists.values.reduce(0) { $0 + $1.shown }
        guard total >= Self.minEvidence, !artistKey.isEmpty else { return 1 }
        let overall = artists.values.reduce(0) { $0 + $1.engaged } / max(total, 1)
        let s = artists[artistKey] ?? Stat()
        let a = 1 + s.engaged, b = 2 + max(0, s.shown - s.engaged)
        var rng = HomeRandom.child(of: seed, "tile-" + artistKey)
        // Beta(a,b) by the mean and spread with a bell-shaped draw (three uniforms), as the shelf order does
        let mean = a / (a + b), sd = (a * b / ((a + b) * (a + b) * (a + b + 1))).squareRoot()
        let draw = mean + sd * 2 * (Double.random(in: -1...1, using: &rng) + Double.random(in: -1...1, using: &rng) + Double.random(in: -1...1, using: &rng)) / 3
        let ref = max(0.05, 0.5 * overall + 0.1)
        return min(1.4, max(0.7, 0.85 + 0.5 * (draw - ref) / max(ref, 0.1)))
    }

    mutating func noteEngaged(_ section: HomeSection) { stats[Self.key(of: section), default: Stat()].engaged += 1 }

    /// Shelves that stay where the page design puts them: the start-here row, recently played, the films-and-people block, the artists pair and the main language's shelf.
    static func isAnchored(_ s: HomeSection, mainLanguage: String?) -> Bool {
        switch s.kind {
        case .quickPicks, .recentlyPlayed, .graph, .artistsYouLove: return true
        case .languageMix: return mainLanguage.map { s.id == "languageMix-" + $0 } ?? false
        default: return false
        }
    }

    /// A shelf's expected chance of a start, from its counts with a prior of one in four (a shelf is neither trusted nor written off on one visit), and the spread of that estimate.
    static func estimate(_ s: Stat) -> (mean: Double, spread: Double) {
        let a = 1 + s.engaged, b = 3 + max(0, s.shown - s.engaged)
        return (a / (a + b), (a * b / ((a + b) * (a + b) * (a + b + 1))).squareRoot())
    }

    /// Reorders the movable shelves among the places movable shelves already hold. `seed` makes the exploration repeatable: the same feed seed gives the same order.
    func reorder(_ sections: inout [HomeSection], seed: UInt64, mainLanguage: String?) {
        guard stats.values.reduce(0, { $0 + $1.shown }) >= Self.minEvidence else { return }
        let slots = sections.indices.filter { !Self.isAnchored(sections[$0], mainLanguage: mainLanguage) }
        guard slots.count > 1 else { return }
        var rng = HomeRandom.child(of: seed, "shelfOrder")
        let scored: [(section: HomeSection, score: Double)] = slots.map { i in
            let e = Self.estimate(stats[Self.key(of: sections[i])] ?? Stat())
            // Exploration: a bounded wobble of one spread either way (three uniform draws, so it is bell-shaped), larger for a shelf with little evidence.
            let wobble = (Double.random(in: -1...1, using: &rng) + Double.random(in: -1...1, using: &rng) + Double.random(in: -1...1, using: &rng)) / 3
            return (sections[i], e.mean + e.spread * wobble * 2)
        }
        let avg = scored.reduce(0) { $0 + $1.score } / Double(scored.count)
        let spreadAll = max(0.05, scored.map { abs($0.score - avg) }.max() ?? 0.05)
        let keyed = scored.enumerated().map { (n, x) in (n: n, key: Double(n) - Self.maxShift * (x.score - avg) / spreadAll, section: x.section) }
        let ordered = keyed.sorted { $0.key != $1.key ? $0.key < $1.key : $0.n < $1.n }.map(\.section)
        for (slot, s) in zip(slots, ordered) { sections[slot] = s }
    }
}

/// Page-level rhythm: two shelves of the same shape (all artists, all albums, all songs) are not shown back to back when a different one can come between them.
enum HomePageRhythm {
    static func shape(_ s: HomeSection) -> HomeItem.Kind? {
        var count: [HomeItem.Kind: Int] = [:]
        for i in s.items { count[i.kind, default: 0] += 1 }
        return count.max { $0.value != $1.value ? $0.value < $1.value : $0.key.rawValue > $1.key.rawValue }?.key
    }

    /// Moves a later movable shelf of a different shape up next to a shelf that repeats the one before it (looking at most `window` shelves ahead). Anchored shelves never move.
    static func separate(_ sections: inout [HomeSection], mainLanguage: String?, window: Int = 3) {
        guard sections.count > 2 else { return }
        var i = 1
        while i < sections.count {
            let prev = sections[i - 1], cur = sections[i]
            if let a = shape(prev), a == shape(cur),
               !HomeShelfAffinity.isAnchored(cur, mainLanguage: mainLanguage), cur.kind != .graph {
                let ahead = (i + 1)..<min(sections.count, i + 1 + window)
                if let j = ahead.first(where: { shape(sections[$0]) != a && !HomeShelfAffinity.isAnchored(sections[$0], mainLanguage: mainLanguage) }) {
                    sections.insert(sections.remove(at: j), at: i)
                }
            }
            i += 1
        }
    }
}

/// The saved counts: a small file in the app's defaults, read once per compose and written when a feed is shown or a shelf is used.
@MainActor
final class HomeShelfAffinityStore {
    static let shared = HomeShelfAffinityStore()
    private let key = "laydio.home.shelfAffinity"
    private let defaults: UserDefaults
    private(set) var value: HomeShelfAffinity
    private var lastShownSeed: UInt64?

    init(defaults: UserDefaults = .app) {
        self.defaults = defaults
        value = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(HomeShelfAffinity.self, from: $0) } ?? HomeShelfAffinity()
    }

    /// Counted once per feed seed, however many times the same feed is published.
    func shown(_ feed: HomeFeed) {
        guard feed.mode == .full || feed.mode == .light, lastShownSeed != feed.seed else { return }
        lastShownSeed = feed.seed
        value.noteShown(feed.sections); save()
    }

    func engaged(itemID: String, in feed: HomeFeed?) {
        guard let s = feed?.sections.first(where: { $0.items.contains { $0.id == itemID } }), s.kind != .graph else { return }
        value.noteEngaged(s)
        if let a = s.items.first(where: { $0.id == itemID })?.artistKey { value.noteEngaged(artistKey: a) }
        save()
    }

    func clear() { value = HomeShelfAffinity(); lastShownSeed = nil; defaults.removeObject(forKey: key) }
    private func save() { if let d = try? JSONEncoder().encode(value) { defaults.set(d, forKey: key) } }
}
